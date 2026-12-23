import AtprotoClient
import AtprotoTypes
import AtprotoTypesVerify
import AtprotoTypesVerifyMocks
import CommProtocol
import Foundation
import GermConvenienceHTTP
import Testing

@testable import CommProtocolAtproto

private let currentKeys = "lexicon.placeholder.messaging.currentKey"
private let keyPackages = "lexicon.placeholder.messaging.keyPackage"
private let declarations = "com.germnetwork.declaration"

struct OwnRepositoryTests {
	private let owner = "did:web:owner.example"

	/// A repository that holds `records` by collection and record key, as lexicon JSON.
	private func pds(
		of did: String? = nil, _ records: [String: [String: String]] = [:],
		sendsEveryCursor: Bool = false,
		reply: (status: Int, body: String) = (200, "{}")
	) throws -> FakePDS {
		try FakePDS(
			did: Atproto.DID(string: did ?? owner), records: records,
			sendsEveryCursor: sendsEveryCursor, reply: reply)
	}

	@Test(
		"Each collection is listed to the last page, and the records keep their suites",
		arguments: [false, true])
	func listsRecords(sendsEveryCursor: Bool) async throws {
		let pds = try pds(
			[
				currentKeys: [
					"0": currentKeyJSON(counter: 7), "1": currentKeyJSON(),
				],
				keyPackages: [
					"0": keyPackageJSON(counter: 8), "1": keyPackageJSON(),
				],
				declarations: [
					"other": "{}", "self": #"{"currentKey":{"$bytes":"AwcH"}}"#,
				],
				"app.example.other": ["1": "{}"],
			], sendsEveryCursor: sendsEveryCursor)
		let repository = try await OwnRepository(readingFrom: pds)

		#expect(
			repository.records.currentKeys.mapValues(\.counter) == [
				.suite0: 7, .suite1: 41,
			])
		#expect(
			repository.records.currentKeys[.suite1]
				== CurrentKeyRecord(
					identityDescriptor: Data([1, 2, 3, 4]),
					succession: [.init(from: Data([5]), proof: Data([6, 7]))],
					did: DID("did:web:key.example")!, counter: 41,
					signatures: [1: Data([11, 12])]))
		#expect(
			repository.records.keyPackages.mapValues(\.counter) == [
				.suite0: 8, .suite1: 42,
			])
		#expect(
			repository.records.keyPackages[.suite1]
				== KeyPackageRecord(
					keyPackage: Data([21, 22]),
					objects: [Data([23]), Data([24, 25])],
					relay: "relay.example", counter: 42,
					signatures: [1: Data([26, 27, 28, 29])]))
		#expect(repository.records.declaredKey == Data([3, 7, 7]))
		#expect(!repository.records.omitsNewerRecords)
		#expect(
			repository.occupiedPaths == [
				.currentKey(.suite0), .currentKey(.suite1), .keyPackage(.suite0),
				.keyPackage(.suite1), .declaration,
			])
		#expect(
			await pds.calls.allSatisfy {
				$0.query[
					$0.method == "com.atproto.repo.listRecords" ? "repo" : "did"
				] == owner
			})
	}

	@Test("The declaration's key is read, and no declaration gives none")
	func readsDeclaredKey() async throws {
		let declaration = """
			{"$type":"com.germnetwork.declaration","version":"1.0.0",
			"currentKey":{"$bytes":"AwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcH"}}
			"""
		let declared = try await OwnRepository(
			readingFrom: pds([declarations: ["self": declaration]]))
		#expect(
			declared.records.declaredKey == Data([3] + Array(repeating: 7, count: 32)))
		#expect(declared.occupiedPaths == [.declaration])

		let undeclared = try await OwnRepository(
			readingFrom: pds([declarations: ["other": declaration]]))
		#expect(undeclared.records.declaredKey == nil)
		#expect(undeclared.occupiedPaths.isEmpty)
	}

	@Test("A declaration without a readable key still counts as one")
	func reportsMalformedDeclaration() async throws {
		for declaration in [
			"{}", #"{"currentKey":"AwcH"}"#, #"{"currentKey":{"$bytes":7}}"#,
		] {
			let repository = try await OwnRepository(
				readingFrom: pds([declarations: ["self": declaration]]))
			#expect(repository.records.declaredKey == Data())
			#expect(repository.occupiedPaths == [.declaration])
		}
	}

	@Test("A record of an unsupported suite, or a malformed one of a newer format, is newer")
	func reportsNewerRecords() async throws {
		for (collection, wellFormed) in [
			(currentKeys, currentKeyJSON()), (keyPackages, keyPackageJSON()),
		] {
			for (key, record) in [
				("2", wellFormed), ("65535", "{}"),
				("1", #"{"sigV2":{"$bytes":"AQ"}}"#),
				("1", #"{"sigV1":1,"sigV3":1}"#),
				("01", #"{"sigV2":{"$bytes":"AQ"}}"#),
			] {
				let repository = try await OwnRepository(
					readingFrom: pds([collection: [key: record]]))
				#expect(
					repository.records.omitsNewerRecords, "\(collection)/\(key)"
				)
				#expect(repository.records.currentKeys.isEmpty)
				#expect(repository.records.keyPackages.isEmpty)
			}
		}

		// One that these types hold isn't left out.
		let newer = String(currentKeyJSON().dropLast()) + #","sigV2":{"$bytes":"AQ"}}"#
		let repository = try await OwnRepository(
			readingFrom: pds([currentKeys: ["1": newer]]))
		#expect(
			repository.records.currentKeys[.suite1]?.signatures
				== [1: Data([11, 12]), 2: Data([1])])
		#expect(!repository.records.omitsNewerRecords)
	}

	@Test("A malformed record of this format, or one whose key is no suite, is only left out")
	func leavesOutMalformedRecords() async throws {
		let malformed = #"{"sigV1":{"$bytes":"AQ"}}"#
		let noSuites = ["01", "-0", "65536", "self"]
		let repository = try await OwnRepository(
			readingFrom: pds([
				currentKeys: Dictionary(
					uniqueKeysWithValues: [("1", malformed)]
						+ noSuites.map { ($0, currentKeyJSON()) }),
				keyPackages: Dictionary(
					uniqueKeysWithValues: [("1", malformed)]
						+ noSuites.map { ($0, keyPackageJSON()) }),
			]))
		#expect(repository.records.currentKeys.isEmpty)
		#expect(repository.records.keyPackages.isEmpty)
		#expect(!repository.records.omitsNewerRecords)
		#expect(repository.occupiedPaths == [.currentKey(.suite1), .keyPackage(.suite1)])
	}

	@Test(
		"A write creates records at free paths and updates those at occupied ones, in one call"
	)
	func createsAndUpdates() async throws {
		let identity = try TestIdentity(did: owner)
		for (records, currentKey, keyPackage) in [
			([:], "create", "create"),
			([currentKeys: ["1": "{}"]], "update", "create"),
			([keyPackages: ["1": "{}"]], "create", "update"),
			([currentKeys: ["1": "{}"], keyPackages: ["1": "{}"]], "update", "update"),
			([currentKeys: ["01": "{}"]], "create", "create"),
		] as [([String: [String: String]], String, String)] {
			let pds = try pds(records)
			try await pds.writeDirectoryRecords(planning: identity.publish)
			#expect(
				try await pds.writes().map(\.summary) == [
					"\(currentKey) \(currentKeys)/1",
					"\(keyPackage) \(keyPackages)/1",
				])
		}

		// An account of the predecessor protocol already has a declaration.
		let declared = try pds([declarations: ["self": "{}"]])
		try await declared.writeDirectoryRecords(
			planning: TestIdentity(did: owner, classicalSeed: 9).publish)
		#expect(
			try await declared.writes().map(\.summary) == [
				"update \(declarations)/self", "create \(currentKeys)/1",
				"create \(keyPackages)/1",
			])

		// A new KeyPackage under a published key leaves the key's record alone.
		let first = try identity.publish(over: .init(omitsNewerRecords: false))
		let currentKey = try #require(first.currentKey)
		let second = try pds([
			currentKeys: [
				"1": """
				{"identityDescriptor":{"$bytes":"\(base64(currentKey.identityDescriptor))"},
				"succession":[],"did":"\(owner)","counter":1,
				"sigV1":{"$bytes":"\(base64(try #require(currentKey.signatures[1])))"}}
				"""
			],
			keyPackages: [
				"1": """
				{"keyPackage":{"$bytes":"FRY"},"objects":[{"$bytes":"Fw"},{"$bytes":"GBk"}],
				"relay":"relay.example","counter":1,
				"sigV1":{"$bytes":"\(base64(try #require(first.keyPackage.signatures[1])))"}}
				"""
			],
		])
		try await second.writeDirectoryRecords {
			try RecordWritePlan(
				publishing: identity.keyPackage, over: $0, counters: .init(),
				keyPackageReference: SlimKeyPackageRef.init)
		}
		let writes = try await second.writes()
		#expect(writes.map(\.summary) == ["update \(keyPackages)/1"])
		#expect(writes.first?.value["counter"] as? Int == 2)
	}

	@Test("A write names the commit that was current before the records were read")
	func guardsAgainstChanges() async throws {
		let pds = try pds()
		try await pds.writeDirectoryRecords(planning: TestIdentity(did: owner).publish)
		let calls = await pds.calls
		#expect(
			calls.map(\.method) == [
				"com.atproto.sync.getLatestCommit",
				"com.atproto.repo.listRecords", "com.atproto.repo.listRecords",
				"com.atproto.repo.listRecords", "com.atproto.repo.applyWrites",
			])
		#expect(calls.last?.body["swapCommit"] as? String == pds.commits[0])
	}

	@Test("A plan's records and declaration are written to their paths with their types")
	func appliesPlan() async throws {
		let pds = try pds()
		let identity = try TestIdentity(did: owner, classicalSeed: 9)
		var plan: RecordWritePlan?
		try await pds.writeDirectoryRecords {
			let made = try identity.publish(over: $0)
			plan = made
			return made
		}
		let written = try #require(plan)
		let currentKey = try #require(written.currentKey)
		let hop = try #require(currentKey.succession.first)
		func bytes(_ data: Data) -> [String: String] {
			["$bytes": base64(data)]
		}
		let expected: [String: Any] = [
			"repo": owner,
			"swapCommit": pds.commits[0],
			"writes": [
				[
					"$type": "com.atproto.repo.applyWrites#create",
					"collection": "com.germnetwork.declaration", "rkey": "self",
					"value": [
						"$type": "com.germnetwork.declaration",
						"version": "1.0.0",
						"currentKey": ["$bytes": "AwcH"],
						"nested": [1, true, NSNull()],
					],
				],
				[
					"$type": "com.atproto.repo.applyWrites#create",
					"collection": currentKeys, "rkey": "1",
					"value": [
						"$type": currentKeys,
						"identityDescriptor": bytes(
							currentKey.identityDescriptor),
						"succession": [
							[
								"from": bytes(hop.from),
								"proof": bytes(hop.proof),
							]
						],
						"did": owner, "counter": 1,
						"sigV1": bytes(
							try #require(currentKey.signatures[1])),
					],
				],
				[
					"$type": "com.atproto.repo.applyWrites#create",
					"collection": keyPackages, "rkey": "1",
					"value": [
						"$type": keyPackages,
						"keyPackage": ["$bytes": "FRY"],
						"objects": [["$bytes": "Fw"], ["$bytes": "GBk"]],
						"relay": "relay.example", "counter": 1,
						"sigV1": bytes(
							try #require(
								written.keyPackage.signatures[1])),
					],
				],
			],
		]
		let body = try #require(await pds.calls.last?.body)
		#expect(try sortedJSON(body) == sortedJSON(expected))
	}

	@Test("A change to the repository after it was read is reported as one")
	func reportsChangedRepository() async throws {
		let pds = try pds(
			reply: (400, #"{"error":"InvalidSwap","message":"Commit was at x"}"#))
		await #expect {
			try await pds.writeDirectoryRecords(
				planning: TestIdentity(did: owner).publish)
		} throws: {
			if case RepositoryError.repositoryChanged = $0 { true } else { false }
		}
	}

	@Test("Any other error from the call passes through")
	func passesOtherErrorsThrough() async throws {
		let invalid = try pds(reply: (400, #"{"error":"InvalidRequest","message":"m"}"#))
		await #expect {
			try await invalid.writeDirectoryRecords(
				planning: TestIdentity(did: owner).publish)
		} throws: {
			if case Atproto.XRPC.ParseError.xrpcError(_, let response) = $0 {
				response.error == "InvalidRequest"
			} else {
				false
			}
		}
		let failing = try pds(reply: (500, ""))
		await #expect(throws: Atproto.XRPC.ParseError.self) {
			try await failing.writeDirectoryRecords(
				planning: TestIdentity(did: owner).publish)
		}
	}

	@Test(
		"A plan is made over the records this write read, and names the commit read before them"
	)
	func plansOverRecordsItRead() async throws {
		let pds = try pds([declarations: ["self": #"{"currentKey":{"$bytes":"AQID"}}"#]])
		let identity = try TestIdentity(did: owner)
		try await pds.writeDirectoryRecords {
			#expect($0.declaredKey == Data([1, 2, 3]))
			// Another writer's change, which this plan knows nothing of.
			await pds.change()
			return try identity.publish(over: $0)
		}
		#expect(await pds.calls.last?.body["swapCommit"] as? String == pds.commits[0])
	}

	@Test("An error from planning writes nothing")
	func writesNothingWithoutPlan() async throws {
		struct Refusal: Error {}
		let pds = try pds()
		await #expect(throws: Refusal.self) {
			try await pds.writeDirectoryRecords { _ in throw Refusal() }
		}
		#expect(await !pds.calls.contains { $0.method == "com.atproto.repo.applyWrites" })
	}

	@Test("A plan for another DID is refused before anything is written")
	func refusesOtherAccount() async throws {
		for (owner, did) in [
			(owner, "did:web:other.example"), (owner, "did:web:Owner.example"),
			("did:web:caf\u{E9}.example", "did:web:cafe\u{301}.example"),
		] {
			let pds = try pds(of: owner)
			await #expect {
				try await pds.writeDirectoryRecords(
					planning: TestIdentity(did: did).publish)
			} throws: {
				if case RepositoryError.didMismatch = $0 { true } else { false }
			}
			#expect(
				await !pds.calls.contains {
					$0.method == "com.atproto.repo.applyWrites"
				})
		}
	}
}

/// The base64 text of `data` without padding, as in lexicon JSON.
private func base64(_ data: Data) -> String {
	data.base64EncodedString().replacing("=", with: "")
}

/// The record `SampleRecord.currentKey` with one hop, as lexicon JSON.
private func currentKeyJSON(counter: Int = 41) -> String {
	"""
	{"$type":"lexicon.placeholder.messaging.currentKey",
	"identityDescriptor":{"$bytes":"AQIDBA"},
	"succession":[{"from":{"$bytes":"BQ"},"proof":{"$bytes":"Bgc"}}],
	"did":"did:web:key.example","counter":\(counter),"sigV1":{"$bytes":"Cww"}}
	"""
}

/// The record `SampleRecord.keyPackage` as lexicon JSON.
private func keyPackageJSON(counter: Int = 42) -> String {
	"""
	{"$type":"lexicon.placeholder.messaging.keyPackage",
	"keyPackage":{"$bytes":"FRY"},"objects":[{"$bytes":"Fw"},{"$bytes":"GBk"}],
	"relay":"relay.example","counter":\(counter),"sigV1":{"$bytes":"GhscHQ"}}
	"""
}

/// An identity key to publish: a genesis, or the first successor of a declared classical key.
private struct TestIdentity {
	let keyPackage: KeyPackagePublication
	private let publication: IdentityPublication
	private let declaration: ClassicalDeclaration?

	init(did: String, classicalSeed: UInt8? = nil) throws {
		let claim = Claim.atproto(try #require(DID(did)))
		let key = try #require(
			IdentitySigningKey(
				suite: .suite1, scheme: .mldsa65,
				seed: Data(repeating: 1, count: 32)))
		let root = try classicalSeed.map { seed in
			let key = try #require(
				IdentitySigningKey(
					suite: .suite0, scheme: .ed25519,
					seed: Data(repeating: seed, count: 32)))
			return (
				key: key,
				descriptor: try #require(
					IdentityDescriptor(
						key: key.verifyingKey, claim: claim, lineage: nil,
						depth: 0,
						authority: nil))
			)
		}
		let descriptor = try #require(
			IdentityDescriptor(
				key: key.verifyingKey, claim: claim,
				lineage: root?.descriptor.lineageID,
				depth: root == nil ? 0 : 1, authority: nil))
		keyPackage = try #require(
			KeyPackagePublication(
				keyPackage: Data([21, 22]), objects: [Data([23]), Data([24, 25])],
				relay: "relay.example", descriptor: descriptor, signingKey: key))
		let hops = try root.map {
			SuccessionHop(
				predecessor: $0.descriptor,
				proof: try #require(
					try SuccessionProof(
						from: $0.descriptor, signedBy: $0.key,
						to: descriptor,
						signedBy: key)))
		}
		publication = try #require(
			IdentityPublication(keyPackage: keyPackage, hops: hops.map { [$0] } ?? []))
		// The key in the JSON isn't the one beside it, to show that the JSON is what is written.
		declaration = root.map {
			ClassicalDeclaration(
				currentKey: Data([3]) + $0.key.verifyingKey.rawRepresentation,
				recordJSON: Data(
					"""
					{"$type":"com.germnetwork.declaration","version":"1.0.0",
					"currentKey":{"$bytes":"AwcH"},"nested":[1,true,null]}
					""".utf8))
		}
	}

	func publish(over published: PublishedRecords) throws -> RecordWritePlan {
		try RecordWritePlan(
			publishing: publication, declaration: declaration, over: published,
			counters: .init(), keyPackageReference: SlimKeyPackageRef.init)
	}
}

/// A PDS that serves one repository, a record to a page, and takes any write.
private actor FakePDS: Atproto.XRPC.AuthCallable {
	struct Call {
		let method: String
		let query: [String: String]
		let bodyJSON: Data?

		var body: [String: Any] {
			bodyJSON.flatMap { try? JSONSerialization.jsonObject(with: $0) }
				as? [String: Any] ?? [:]
		}
	}

	struct Write {
		let json: [String: Any]

		var collection: String { json["collection"] as? String ?? "" }
		var rkey: String { json["rkey"] as? String ?? "" }
		var value: [String: Any] { json["value"] as? [String: Any] ?? [:] }
		/// The action, and the path it is for.
		var summary: String {
			let type = json["$type"] as? String ?? ""
			return type.replacing("com.atproto.repo.applyWrites#", with: "")
				+ " \(collection)/\(rkey)"
		}
	}

	nonisolated let did: Atproto.DID
	/// The repository's commits, oldest first.
	nonisolated let commits: [String]
	private(set) var calls: [Call] = []
	private var changes = 0
	private let records: [String: [String: String]]
	private let sendsEveryCursor: Bool
	private let reply: (status: Int, body: String)

	/// - Parameter sendsEveryCursor: Whether an empty page has a cursor too.
	init(
		did: Atproto.DID, records: [String: [String: String]], sendsEveryCursor: Bool,
		reply: (status: Int, body: String)
	) throws {
		self.did = did
		self.records = records
		self.sendsEveryCursor = sendsEveryCursor
		self.reply = reply
		commits = try (0..<2).map { try RepoFixture.block(.integer($0)).cid.rawValue }
	}

	func change() {
		changes = 1
	}

	nonisolated func writes() async throws -> [Write] {
		let applied = await calls.filter { $0.method == "com.atproto.repo.applyWrites" }
		try #require(applied.count == 1)
		return (applied[0].body["writes"] as? [[String: Any]] ?? []).map(Write.init)
	}

	func response(_ request: XRPCRequestComponents) async throws -> HTTPDataResponse {
		let call = Call(
			method: request.relativePath.replacing("/xrpc/", with: ""),
			query: Dictionary(
				uniqueKeysWithValues: request.queryItems.map {
					($0.name, $0.value ?? "")
				}),
			bodyJSON: request.body)
		calls.append(call)
		let (status, body) =
			switch call.method {
			case "com.atproto.sync.getLatestCommit":
				(200, #"{"cid":"\#(commits[changes])","rev":"3lbwqrstuvwxy"}"#)
			// Far more pages than any test has, so the caller doesn't stop.
			case "com.atproto.repo.listRecords" where calls.count > 100: (500, "")
			case "com.atproto.repo.listRecords": (200, page(call.query))
			case "com.atproto.repo.applyWrites": reply
			default: (501, "")
			}
		return HTTPDataResponse(
			data: Data(body.utf8), response: .init(status: .init(code: status)))
	}

	private func page(_ query: [String: String]) -> String {
		let collection = query["collection"] ?? ""
		let cursor = query["cursor"] ?? ""
		let next = (records[collection] ?? [:]).sorted { $0.key < $1.key }
			.first { $0.key > cursor }
		guard let (key, value) = next else {
			return sendsEveryCursor
				? #"{"cursor":"\#(cursor)","records":[]}"# : #"{"records":[]}"#
		}
		let cid = commits[0]
		return """
			{"cursor":"\(key)","records":[
			{"uri":"at://\(did.rawValue)/\(collection)/\(key)","cid":"\(cid)","value":\(value)}]}
			"""
	}
}
