import AtprotoTypes
import AtprotoTypesVerify
import AtprotoTypesVerifyMocks
import CommProtocol
import Crypto
import Foundation
import Testing

@testable import CommProtocolAtproto

private typealias ProofError = Atproto.Repo.ProofError

private let keyPackagePath = "lexicon.placeholder.messaging.keyPackage/1"
private let policyPath = "lexicon.placeholder.messaging.bsky/self"

struct RepositoryReaderTests {
	private let did = DID("did:web:owner.example")!
	private let subject = DID("did:web:served.example")!
	private let repository = Atproto.DID(method: .web, identifier: "owner.example")
	private let key = P256.Signing.PrivateKey()

	private func reader() throws -> RepositoryReader {
		try RepositoryReader(
			did: did,
			document: RepoFixture.document(did: repository, key: key.publicKey))
	}

	/// What every method that reads a record finds, by name.
	private func read(_ car: Data) throws -> [String: Bool] {
		let reader = try reader()
		return [
			"currentKey": try reader.currentKey(of: .suite1, provenByCAR: car) != nil,
			"keyPackage": try reader.keyPackage(of: .suite1, provenByCAR: car) != nil,
			"replacedKeyPackage": try reader.replacedKeyPackage(
				of: .suite1, provenByCAR: car) != nil,
			"blueskyPolicy": try reader.blueskyPolicy(provenByCAR: car) != nil,
			"authority": try reader.authority(for: subject, provenByCAR: car) != nil,
		]
	}

	@Test("Each kind of record is read from its path, with its CID and the commit's rev")
	func readsProvenRecords() throws {
		let rev = "3mabcdefghijk"
		let car = try repositoryCAR(
			of: repository,
			records: [
				"lexicon.placeholder.messaging.currentKey/0":
					SampleRecord.currentKey.setting("counter", to: .integer(1)),
				"lexicon.placeholder.messaging.currentKey/1": SampleRecord
					.currentKey,
				"lexicon.placeholder.messaging.keyPackage/0":
					SampleRecord.keyPackage.setting("counter", to: .integer(2)),
				"lexicon.placeholder.messaging.keyPackage/1": SampleRecord
					.keyPackage,
				"lexicon.placeholder.messaging.bsky/self": SampleRecord
					.blueskyPolicy,
				"lexicon.placeholder.messaging.authority/did:web:other.example":
					SampleRecord.authority.setting("proofs", to: .array([])),
				"lexicon.placeholder.messaging.authority/did:web:served.example":
					SampleRecord.authority,
			],
			rev: rev, signedBy: key)
		func check<Record>(
			_ record: VerifiedRecord<Record>, _ path: RecordPath, _ sample: DAGCBORValue
		) throws {
			#expect(record.repository == did)
			#expect(record.path == path)
			#expect(record.cid == (try RepoFixture.block(sample).cid.rawValue))
			#expect(record.revision == rev)
		}
		let reader = try reader()
		#expect(reader.did == did)

		let currentKey = try #require(
			try reader.currentKey(of: .suite1, provenByCAR: car))
		try check(currentKey, .currentKey(.suite1), SampleRecord.currentKey)
		#expect(
			currentKey.record
				== CurrentKeyRecord(
					identityDescriptor: Data([1, 2, 3, 4]),
					succession: [
						.init(from: Data([5]), proof: Data([6, 7])),
						.init(from: Data([8]), proof: Data([9, 10])),
					],
					did: DID("did:web:key.example")!, counter: 41,
					signatures: [1: Data([11, 12])]))

		let keyPackage = try #require(
			try reader.keyPackage(of: .suite1, provenByCAR: car))
		try check(keyPackage, .keyPackage(.suite1), SampleRecord.keyPackage)
		#expect(
			keyPackage.record
				== KeyPackageRecord(
					keyPackage: Data([21, 22]),
					objects: [Data([23]), Data([24, 25])],
					relay: "relay.example", counter: 42,
					signatures: [1: Data([26, 27, 28, 29])]))
		#expect(
			try reader.replacedKeyPackage(of: .suite1, provenByCAR: car)
				== ReplacedKeyPackageRecord(keyPackage))

		let policy = try #require(try reader.blueskyPolicy(provenByCAR: car))
		try check(policy, .blueskyPolicy, SampleRecord.blueskyPolicy)
		#expect(policy.record == .follows)

		let authority = try #require(try reader.authority(for: subject, provenByCAR: car))
		try check(authority, .authority(for: subject), SampleRecord.authority)
		#expect(
			authority.record
				== AuthorityRecord(
					did: subject, proofs: [Data([31, 32]), Data([33])]))
	}

	@Test("A proof that the repository has no such record gives none")
	func readsAbsence() throws {
		let car = try repositoryCAR(
			of: repository,
			records: ["app.example.other/self": SampleRecord.blueskyPolicy],
			signedBy: key)
		#expect(try read(car).values.allSatisfy { !$0 })
	}

	@Test("A proof with a changed or missing block is refused")
	func refusesTamperedProof() throws {
		let reader = try reader()
		let blocks = try repositoryBlocks(
			of: repository,
			records: [policyPath: RepoFixture.block(SampleRecord.blueskyPolicy)],
			signedBy: key)
		func policy(_ blocks: [RepoFixture.Block]) throws -> BlueskyPolicyRecord? {
			try reader.blueskyPolicy(
				provenByCAR: RepoFixture.car(root: blocks[0].cid, blocks: blocks))?
				.record
		}
		#expect(try policy(blocks) == .follows)

		for index in blocks.indices {
			let cid = blocks[index].cid
			var changed = blocks
			var bytes = blocks[index].bytes
			bytes[bytes.count - 1] ^= 1
			changed[index] = .init(cid: cid, bytes: bytes)
			#expect(throws: ProofError.blockCIDMismatch(cid.rawValue)) {
				try policy(changed)
			}

			let missing = blocks.filter { $0.cid != cid }
			#expect(throws: ProofError.missingBlock(cid.rawValue)) {
				try reader.blueskyPolicy(
					provenByCAR: RepoFixture.car(
						root: blocks[0].cid, blocks: missing))
			}
		}

		let commit = try DAGCBORDecoder.decode(blocks[0].bytes)
		let forged = try RepoFixture.block(
			commit.setting("rev", to: .string("3mabcdefghijk")))
		#expect(throws: ProofError.signatureDidNotVerify) {
			try policy([forged] + blocks.dropFirst())
		}
	}

	@Test("A proof from another DID's repository is refused, though the same key signed it")
	func refusesOtherRepository() throws {
		let other = Atproto.DID(method: .web, identifier: "other.example")
		let car = try repositoryCAR(
			of: other, records: [policyPath: SampleRecord.blueskyPolicy], signedBy: key)
		#expect(
			throws: ProofError.commitDIDMismatch(
				expected: "did:web:owner.example", found: "did:web:other.example")
		) {
			try reader().blueskyPolicy(provenByCAR: car)
		}
	}

	@Test("A commit that the document's signing key didn't sign is refused")
	func refusesOtherSigningKey() throws {
		let car = try repositoryCAR(
			of: repository, records: [policyPath: SampleRecord.blueskyPolicy],
			signedBy: P256.Signing.PrivateKey())
		#expect(throws: ProofError.signatureDidNotVerify) {
			try reader().blueskyPolicy(provenByCAR: car)
		}
	}

	@Test("A commit whose rev is not a TID is refused")
	func refusesInvalidRevision() throws {
		for rev in ["", "zzzzzzzzzzzzz", "3lbwqrstuvwx", "3LBWQRSTUVWXY"] {
			let car = try repositoryCAR(
				of: repository, records: [policyPath: SampleRecord.blueskyPolicy],
				rev: rev, signedBy: key)
			#expect(throws: Atproto.TID.Errors.self) {
				try reader().blueskyPolicy(provenByCAR: car)
			}
		}
	}

	@Test("A document whose id differs from the DID, even in case alone, is refused")
	func refusesOtherDocument() throws {
		for (resolved, id) in [
			("did:web:owner.example", "did:web:other.example"),
			("did:web:owner.example", "did:web:Owner.example"),
			("did:web:caf\u{E9}.example", "did:web:cafe\u{301}.example"),
			("did:web:owner.example", ""),
		] {
			let methods = try RepoFixture.document(
				did: Atproto.DID(string: resolved), key: key.publicKey
			).verificationMethod
			#expect {
				try RepositoryReader(
					did: DID(resolved)!,
					document: .init(
						id: id, alsoKnownAs: nil,
						verificationMethod: methods))
			} throws: {
				if case RepositoryError.didMismatch = $0 { true } else { false }
			}
		}
	}

	@Test(
		"A DID maps to the same atproto DID, and one with a method atproto doesn't use to none"
	)
	func convertsDID() throws {
		for text in ["did:plc:ewvi7nxzyoun6zhxrhs64oiz", "did:web:Example.COM"] {
			#expect(try Atproto.DID(DID(text)!).rawValue == text)
		}
		#expect(throws: (any Error).self) {
			try Atproto.DID(
				DID("did:key:zQ3shokFTS3brHcDQrn82RUDfCZESWL1ZdCEJwekUDPQiYBme")!)
		}
	}

	@Test("A proven record without the fields of its type counts as absent")
	func readsMalformedRecordAsAbsent() throws {
		let notCBOR = Data([0xff])
		for block in [
			try RepoFixture.block(.map([("$type", .string("app.example.other"))])),
			try RepoFixture.block(.string("follows")),
			.init(
				cid: try ContentIdentifier.compute(codec: .dagCBOR, block: notCBOR),
				bytes: notCBOR),
		] {
			let blocks = try repositoryBlocks(
				of: repository,
				records: [
					"lexicon.placeholder.messaging.currentKey/1": block,
					keyPackagePath: block,
					policyPath: block,
					"lexicon.placeholder.messaging.authority/did:web:served.example":
						block,
				],
				signedBy: key)
			let car = RepoFixture.car(root: blocks[0].cid, blocks: blocks)
			#expect(try read(car).values.allSatisfy { !$0 })
		}
	}

	@Test(
		"A record whose text starts with a byte order mark counts as absent, not as one without it"
	)
	func refusesLossyText() throws {
		let car = try repositoryCAR(
			of: repository,
			records: [
				policyPath: SampleRecord.blueskyPolicy.setting(
					"policy", to: .string("\u{FEFF}follows"))
			],
			signedBy: key)
		// A decoder that keeps the mark loses nothing, so then the record is read with it.
		#expect(try reader().blueskyPolicy(provenByCAR: car)?.record != .follows)
	}
}

/// A did:plc whose signing key was rotated.
struct RotatedKeyTests {
	private let keys = (0..<3).map { _ in P256.Signing.PrivateKey() }

	/// A log that publishes each of `keys` in turn.
	private func log() throws -> OperationLog {
		var log = try OperationLog(signingKey: keys[0].publicKey)
		try log.append(signingKey: keys[1].publicKey)
		try log.append(signingKey: keys[2].publicKey)
		return log
	}

	private func reader(_ log: OperationLog) throws -> RepositoryReader {
		try RepositoryReader(did: DID(log.did.rawValue)!, log: log.entries)
	}

	private func keyPackageCAR(
		of did: Atproto.DID, signedBy key: P256.Signing.PrivateKey
	) throws -> Data {
		try repositoryCAR(
			of: did, records: [keyPackagePath: SampleRecord.keyPackage], signedBy: key)
	}

	@Test("A reader made from a log checks proofs under the log's latest signing key")
	func readsUnderLatestKey() throws {
		let log = try log()
		let reader = try reader(log)
		#expect(reader.did.description == log.did.rawValue)
		let car = try keyPackageCAR(of: log.did, signedBy: keys[2])
		#expect(try reader.keyPackage(of: .suite1, provenByCAR: car)?.record.counter == 42)
	}

	@Test(
		"The log of another DID, one with a forged operation, or any log for a did:web is refused"
	)
	func refusesInvalidLog() throws {
		let log = try log()
		let other = try OperationLog(signingKey: keys[0].publicKey)
		#expect(
			throws: Atproto.PLC.VerifyError.genesisDoesNotHashToTheDID(
				expected: other.did, found: log.did)
		) {
			try RepositoryReader(did: DID(other.did.rawValue)!, log: log.entries)
		}

		var forged = log
		try forged.append(
			signingKey: keys[0].publicKey, signedBy: P256.Signing.PrivateKey())
		#expect(throws: Atproto.PLC.VerifyError.noRotationKeyVerifiedTheSignature) {
			try reader(forged)
		}

		#expect(throws: Atproto.PLC.VerifyError.emptyLog) {
			try RepositoryReader(did: DID(log.did.rawValue)!, log: [])
		}
		#expect(
			throws: Atproto.PLC.VerifyError.notAPlcDID(
				.init(method: .web, identifier: "owner.example"))
		) {
			try RepositoryReader(did: DID("did:web:owner.example")!, log: log.entries)
		}
	}

	@Test("A commit under any earlier key is accepted for a replaced KeyPackage record")
	func acceptsEarlierKeysForReplacedKeyPackage() throws {
		var log = try log()
		var logs = [log]
		// The search also has to pass operations that publish no usable signing key.
		try log.append(signingKey: nil)
		try log.append(signingKey: InvalidPublicKey())
		logs.append(log)
		try log.append(signingKey: P256.Signing.PrivateKey().publicKey)
		logs.append(log)
		try log.appendTombstone()
		logs.append(log)

		for log in logs {
			for key in keys {
				let record = try reader(log).replacedKeyPackage(
					of: .suite1,
					provenByCAR: keyPackageCAR(of: log.did, signedBy: key))
				#expect(record?.record.counter == 42)
			}
		}
	}

	@Test("A commit under the current key is accepted for a replaced KeyPackage record")
	func acceptsCurrentKeyForReplacedKeyPackage() throws {
		let log = try log()
		let car = try keyPackageCAR(of: log.did, signedBy: keys[2])
		#expect(
			try reader(log).replacedKeyPackage(of: .suite1, provenByCAR: car)?.record
				.counter
				== 42)
	}

	@Test("A commit under an earlier key is refused for every current record")
	func refusesEarlierKeyForCurrentRecords() throws {
		let log = try log()
		let reader = try reader(log)
		let car = try repositoryCAR(
			of: log.did,
			records: [
				"lexicon.placeholder.messaging.currentKey/1": SampleRecord
					.currentKey,
				keyPackagePath: SampleRecord.keyPackage,
				policyPath: SampleRecord.blueskyPolicy,
				"lexicon.placeholder.messaging.authority/did:web:served.example":
					SampleRecord.authority,
			],
			signedBy: keys[1])
		#expect(try reader.replacedKeyPackage(of: .suite1, provenByCAR: car) != nil)

		#expect(throws: ProofError.signatureDidNotVerify) {
			try reader.currentKey(of: .suite1, provenByCAR: car)
		}
		#expect(throws: ProofError.signatureDidNotVerify) {
			try reader.keyPackage(of: .suite1, provenByCAR: car)
		}
		#expect(throws: ProofError.signatureDidNotVerify) {
			try reader.blueskyPolicy(provenByCAR: car)
		}
		#expect(throws: ProofError.signatureDidNotVerify) {
			try reader.authority(for: DID("did:web:served.example")!, provenByCAR: car)
		}
	}

	@Test("A commit under a key that only a nullified operation names is refused")
	func refusesNullifiedKey() throws {
		let thief = P256.Signing.PrivateKey()
		var log = try OperationLog(signingKey: keys[0].publicKey)
		try log.append(signingKey: thief.publicKey, nullified: true)
		try log.append(signingKey: keys[1].publicKey)
		let reader = try reader(log)

		#expect(throws: ProofError.signatureDidNotVerify) {
			try reader.replacedKeyPackage(
				of: .suite1,
				provenByCAR: keyPackageCAR(of: log.did, signedBy: thief))
		}
		#expect(
			try reader.replacedKeyPackage(
				of: .suite1,
				provenByCAR: keyPackageCAR(of: log.did, signedBy: keys[0]))
				!= nil)
	}

	@Test("A DID that has only a document offers no earlier key")
	func refusesEarlierKeyWithoutLog() throws {
		let did = Atproto.DID(method: .web, identifier: "owner.example")
		let reader = try RepositoryReader(
			did: DID(did.rawValue)!,
			document: RepoFixture.document(did: did, key: keys[1].publicKey))
		#expect(throws: ProofError.signatureDidNotVerify) {
			try reader.replacedKeyPackage(
				of: .suite1, provenByCAR: keyPackageCAR(of: did, signedBy: keys[0]))
		}
	}

	@Test("A proof that an earlier key signed can show that there is no such record")
	func readsAbsenceUnderEarlierKey() throws {
		let log = try log()
		let car = try repositoryCAR(
			of: log.did, records: [policyPath: SampleRecord.blueskyPolicy],
			signedBy: keys[0])
		#expect(try reader(log).replacedKeyPackage(of: .suite1, provenByCAR: car) == nil)
	}

	@Test("A tampered proof is refused for a replaced KeyPackage record under every key")
	func refusesTamperedProofUnderEarlierKey() throws {
		var log = try log()
		let reader = try reader(log)
		let record = try RepoFixture.block(SampleRecord.keyPackage)
		for key in keys {
			let blocks = try repositoryBlocks(
				of: log.did, records: [keyPackagePath: record], signedBy: key)
			#expect(throws: ProofError.missingBlock(record.cid.rawValue)) {
				try reader.replacedKeyPackage(
					of: .suite1,
					provenByCAR: RepoFixture.car(
						root: blocks[0].cid, blocks: blocks.dropLast()))
			}
			#expect(throws: Atproto.TID.Errors.self) {
				try reader.replacedKeyPackage(
					of: .suite1,
					provenByCAR: repositoryCAR(
						of: log.did,
						records: [keyPackagePath: SampleRecord.keyPackage],
						rev: "zzzzzzzzzzzzz", signedBy: key))
			}
		}

		// If no key verifies the commit, the error is the one under the current document.
		try log.append(signingKey: nil)
		#expect(throws: ProofError.noAtprotoSigningKey) {
			try self.reader(log).replacedKeyPackage(
				of: .suite1,
				provenByCAR: keyPackageCAR(
					of: log.did, signedBy: P256.Signing.PrivateKey()))
		}
	}
}
