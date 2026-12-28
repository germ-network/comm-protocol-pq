import Foundation
import Testing

@testable import CommProtocol

struct RecordWritePlanTests {
	private let genesis: Identity
	private let second: Identity
	private let third: Identity
	/// Another lineage of the same DID.
	private let otherGenesis: Identity
	/// The key of the declaration in `declared`, and the first post-quantum key under it.
	private let classical: Identity
	private let first: Identity

	private let none = PublishedRecords(omitsNewerRecords: false)
	private let declared: PublishedRecords
	private let malformed = Data("malformed".utf8)

	init() throws {
		genesis = try Identity(seed: Data(repeating: 1, count: 32))
		second = try genesis.successor(seed: 2)
		third = try second.successor(seed: 3)
		otherGenesis = try Identity(seed: Data(repeating: 5, count: 32))
		classical = try Identity(seed: Data(repeating: 6, count: 32), suite: .suite0)
		first = try classical.successor(seed: 7)
		declared = PublishedRecords(
			declaredKey: classical.declaration.currentKey, omitsNewerRecords: false)
	}

	/// Returns the root and first post-quantum key of a lineage under a fresh classical key.
	private func otherClassical() throws -> (Identity, Identity) {
		let root = try Identity(seed: Data(repeating: 10, count: 32), suite: .suite0)
		return (root, try root.successor(seed: 11))
	}

	/// Stands in for SlimMLS, which tells KeyPackages apart and throws for a malformed one.
	private func reference(_ keyPackage: Data) throws -> SlimKeyPackageRef {
		struct Malformed: Error {}
		guard keyPackage != malformed else { throw Malformed() }
		return SlimKeyPackageRef(keyPackage)
	}

	/// Plans to publish the last of `chain`, with the hops between them.
	private func plan(
		_ chain: [Identity], declaring declaration: ClassicalDeclaration? = nil,
		over published: PublishedRecords? = nil, counters: RecordCounters = .init()
	) throws -> RecordWritePlan {
		let publication = IdentityPublication(
			keyPackage: try #require(chain.last).keyPackagePublication(),
			hops: try zip(chain, chain.dropFirst()).map { try $0.hop(to: $1) })
		return try RecordWritePlan(
			publishing: try #require(publication), declaration: declaration,
			over: published ?? none, counters: counters, keyPackageReference: reference)
	}

	private func plan(
		replacing keyPackage: KeyPackagePublication, over published: PublishedRecords,
		counters: RecordCounters = .init()
	) throws -> RecordWritePlan {
		try RecordWritePlan(
			publishing: keyPackage, over: published, counters: counters,
			keyPackageReference: reference)
	}

	private func isSigned(_ record: KeyPackageRecord, by identity: Identity) throws -> Bool {
		try record.isSigned(
			by: identity.descriptor, reference: reference(record.keyPackage),
			in: aliceDID)
	}

	/// Expects neither `genesis` nor its KeyPackage to be publishable over any of `published`.
	private func expectRefusals(
		_ error: RecordWriteError, over published: [PublishedRecords]
	) throws {
		for (index, published) in published.enumerated() {
			#expect(throws: error, "identity key \(index)") {
				try plan([genesis], over: published)
			}
			#expect(throws: error, "KeyPackage \(index)") {
				try plan(
					replacing: genesis.keyPackagePublication(), over: published)
			}
		}
	}

	// MARK: An identity key

	@Test("A lineage's first write creates a signed key record and KeyPackage record")
	func publishesGenesis() throws {
		let plan = try plan([genesis])
		#expect(plan.suite == .suite1)
		#expect(plan.currentKey?.signedDescriptor() == genesis.descriptor)
		#expect(plan.currentKey?.counter == 1)
		#expect(try isSigned(plan.keyPackage, by: genesis))
		#expect(plan.keyPackage.counter == 1)
		#expect(plan.declaration == nil)
		#expect(plan.counters == RecordCounters(1, 1))
	}

	@Test("A succession writes both records, with higher counters")
	func publishesSuccessor() throws {
		let first = try plan([genesis])
		let plan = try plan(
			[genesis, second], over: none.applying(first), counters: first.counters)
		let record = try #require(plan.currentKey)
		#expect(record.signedDescriptor() == second.descriptor)
		#expect(try record.hops.map(\.predecessor) == [genesis.descriptor])
		#expect(try record.hops.areValid(leadingTo: second.descriptor))
		#expect(record.counter == 2)
		#expect(try isSigned(plan.keyPackage, by: second))
		#expect(plan.keyPackage.counter == 2)
		#expect(plan.counters == RecordCounters(2, 2))
	}

	@Test("A publication needs valid hops that lead to its key, and at least the newest one")
	func refusesBrokenSuccession() throws {
		let fourth = try third.successor(seed: 4)
		func isMade(_ identity: Identity, _ hops: [SuccessionHop]) throws -> Bool {
			IdentityPublication(
				keyPackage: try identity.keyPackagePublication(), hops: hops) != nil
		}
		let (toSecond, toThird) = (
			try genesis.hop(to: second), try second.hop(to: third)
		)
		#expect(try isMade(genesis, []))
		#expect(try isMade(third, [toSecond, toThird]))
		#expect(try isMade(third, [toThird]))

		let proof = toSecond.proof
		let unsigned = SuccessionHop(
			predecessor: genesis.descriptor,
			proof: SuccessionProof(
				from: proof.from, to: proof.to, fromSignature: proof.toSignature,
				toSignature: proof.toSignature))
		#expect(try !isMade(third, [unsigned, toThird]))
		#expect(try !isMade(fourth, [toSecond, third.hop(to: fourth)]))
		#expect(try !isMade(third, [toSecond, second.hop(to: fourth)]))
		#expect(try !isMade(second, []))
		#expect(try !isMade(genesis, [toSecond]))
	}

	@Test("A key can't be published over one of its lineage that it doesn't succeed")
	func refusesToRollBack() throws {
		let fork = try genesis.successor(seed: 9)
		// What is published, and what can't be published over it.
		let refused = [
			([genesis, second], [genesis]),
			([genesis, second], [genesis, fork]),
			([genesis, fork], [genesis, second, third]),
			([genesis], [second, third]),
		]
		for (index, (before, after)) in refused.enumerated() {
			let first = try plan(before)
			for counters in [first.counters, RecordCounters()] {
				#expect(throws: RecordWriteError.notCurrent, "\(index)") {
					try plan(
						after, over: none.applying(first),
						counters: counters)
				}
			}
		}

		for before in [[genesis], [genesis, second], [genesis, second, third]] {
			let first = try plan(before)
			let next = try plan(
				[genesis, second, third], over: none.applying(first),
				counters: first.counters)
			#expect(next.currentKey?.signedDescriptor() == third.descriptor)
		}
	}

	@Test("A new lineage can be published over another, and starts its own counters")
	func startsNewLineage() throws {
		let old = try plan([genesis], counters: RecordCounters(8, 8))
		#expect(old.counters == RecordCounters(9, 9))
		let plan = try plan([otherGenesis], over: none.applying(old))
		#expect(plan.currentKey?.signedDescriptor() == otherGenesis.descriptor)
		#expect(plan.counters == RecordCounters(1, 1))
	}

	@Test("A lineage that another one replaced can't be published again over it")
	func refusesReplacedLineage() throws {
		let old = try plan([genesis])
		let new = try plan([otherGenesis], over: none.applying(old))
		for chain in [[genesis], [genesis, second]] {
			#expect(throws: RecordWriteError.notCurrent) {
				try plan(chain, over: none.applying(new), counters: old.counters)
			}
			let restored = try plan(chain, counters: old.counters)
			#expect(restored.counters == RecordCounters(2, 2))
		}
	}

	// MARK: The declaration

	@Test("The first post-quantum key is published under the declared key, with its hop")
	func publishesUnderDeclaredKey() throws {
		let plan = try plan([classical, first], over: declared)
		#expect(plan.currentKey?.signedDescriptor() == first.descriptor)
		#expect(try plan.currentKey?.hops.map(\.predecessor) == [classical.descriptor])
		#expect(plan.declaration == nil)

		var invalid = declared
		invalid.declaredKey?.removeLast()
		#expect(try self.plan([genesis], over: invalid).declaration == nil)
	}

	@Test("A new lineage goes out in one write with the declaration it is rooted at")
	func publishesNewDeclaration() throws {
		let (newRoot, newFirst) = try otherClassical()
		let declaration = newRoot.declaration
		let old = declared.applying(try plan([classical, first], over: declared))
		for published in [old, none] {
			let plan = try plan(
				[newRoot, newFirst], declaring: declaration, over: published)
			#expect(plan.declaration == declaration)
			#expect(plan.currentKey?.signedDescriptor() == newFirst.descriptor)
			#expect(plan.counters == RecordCounters(1, 1))
		}
	}

	@Test("While there is a declaration, new or published, the hops start from its key")
	func refusesToDropDeclaredKey() throws {
		let (newRoot, newFirst) = try otherClassical()
		let next = try first.successor(seed: 8)
		let published = declared.applying(try plan([classical, first], over: declared))
		let wrongLength = ClassicalDeclaration(
			currentKey: classical.declaration.currentKey.dropLast(), recordJSON: Data())
		let refused: [([Identity], ClassicalDeclaration?)] = [
			([first, next], nil),
			([newRoot, newFirst], nil),
			([classical, first], newRoot.declaration),
			([classical, first], wrongLength),
			([genesis], nil),
			([genesis], newRoot.declaration),
			([genesis], wrongLength),
		]
		for (index, (chain, declaration)) in refused.enumerated() {
			#expect(throws: RecordWriteError.missingHop, "\(index)") {
				try plan(chain, declaring: declaration, over: published)
			}
		}

		#expect(try plan([classical, first, next], over: published).declaration == nil)
		var undeclared = published
		undeclared.declaredKey = nil
		#expect(try plan([first, next], over: undeclared).declaration == nil)
	}

	// MARK: A KeyPackage

	@Test("Replacing a KeyPackage leaves the key record and its counter alone")
	func replacesKeyPackage() throws {
		let first = try plan([genesis], counters: RecordCounters(1, 4))
		let keyPackage = Data("new".utf8)
		let plan = try plan(
			replacing: second.keyPackagePublication(keyPackage),
			over: none.applying(
				try plan(
					[genesis, second], over: none.applying(first),
					counters: first.counters)),
			counters: RecordCounters(3, 6))
		#expect(plan.suite == .suite1)
		#expect(plan.currentKey == nil)
		#expect(plan.declaration == nil)
		#expect(plan.keyPackage.keyPackage == keyPackage)
		#expect(try isSigned(plan.keyPackage, by: second))
		#expect(plan.keyPackage.counter == 7)
		#expect(plan.counters == RecordCounters(3, 7))
	}

	@Test("A KeyPackage is replaced only under the published identity key")
	func refusesKeyPackageOfUnpublishedKey() throws {
		let published = none.applying(try plan([genesis, second]))
		var withoutKey = published
		withoutKey.currentKeys = [:]
		var badSignature = published
		badSignature.currentKeys[.suite1] = published.currentKeys[.suite1]?.with(counter: 9)
		#expect(
			try plan(replacing: second.keyPackagePublication(), over: published)
				.currentKey == nil)
		for (index, (identity, published)) in [
			(second, none), (second, withoutKey), (second, badSignature),
			(genesis, published), (third, published), (otherGenesis, published),
		].enumerated() {
			#expect(throws: RecordWriteError.notCurrent, "\(index)") {
				try plan(
					replacing: identity.keyPackagePublication(), over: published
				)
			}
		}
	}

	// MARK: Counters and versions

	@Test("Counters exceed both the stored ones and those of the lineage's valid records")
	func countersExceedPublishedOnes() throws {
		for (stored, last, next) in [
			(RecordCounters(5, 0), RecordCounters(3, 7), RecordCounters(6, 8)),
			(RecordCounters(0, 5), RecordCounters(7, 3), RecordCounters(8, 6)),
		] {
			let published = none.applying(
				try plan(
					[genesis],
					counters: RecordCounters(
						last.currentKey - 1, last.keyPackage - 1)))
			// The successor's hop shows that its predecessor signed the published records.
			for chain in [[genesis], [genesis, second]] {
				let plan = try plan(chain, over: published, counters: stored)
				#expect(plan.counters == next)
				#expect(plan.currentKey?.counter == next.currentKey)
				#expect(plan.keyPackage.counter == next.keyPackage)
			}
			let plan = try plan(
				replacing: genesis.keyPackagePublication(), over: published,
				counters: stored)
			#expect(
				plan.counters
					== RecordCounters(next.currentKey - 1, next.keyPackage))
		}
	}

	@Test("The counter of a record that the lineage's key did not sign is ignored")
	func ignoresCountersOfInvalidRecords() throws {
		let highest = RecordCounters.maximum
		let published = none.applying(try plan([classical, first]))
		let (key, keyPackage) = (
			try #require(published.currentKeys[.suite1]),
			try #require(published.keyPackages[.suite1])
		)

		func signed(by identity: Identity, for did: DID) throws -> CurrentKeyRecord {
			let inputs = CurrentKeyRecord.signatureInputs(
				versions: [1], descriptor: identity.descriptor, proofs: [],
				did: did,
				counter: highest)
			return CurrentKeyRecord(
				identityDescriptor: try StrictCBOR.encode(identity.descriptor),
				succession: [], did: did, counter: highest,
				signatures: [
					1: try identity.key.signature(
						under: .keyRecord, over: inputs)
				])
		}
		let bob = try Identity(
			seed: Data(repeating: 1, count: 32), claim: .atproto(bobDID))
		let keys = [
			key.with(counter: highest),
			try signed(by: first, for: bobDID),
			try signed(by: bob, for: aliceDID),
		]
		for (index, key) in keys.enumerated() {
			let plan = try plan(
				[classical, first],
				over: PublishedRecords(
					currentKeys: [.suite1: key], omitsNewerRecords: false),
				counters: RecordCounters(2, 2))
			#expect(plan.counters == RecordCounters(3, 3), "key \(index)")
		}

		let otherSuite = KeyPackageRecord.signatureInputs(
			versions: [1], descriptor: classical.descriptor,
			reference: try reference(keyPackage.keyPackage), relay: keyPackage.relay,
			counter: highest, repository: aliceDID)
		let keyPackages = [
			keyPackage.with(counter: highest),
			keyPackage.with(
				counter: highest,
				signatures: [
					1: try suite0Signature(
						seed: Data(repeating: 6, count: 32),
						under: .keyPackageRecord, over: otherSuite)
				]),
			try KeyPackageRecord(
				otherGenesis.keyPackagePublication(), reference: reference(Data()),
				counter: highest),
			KeyPackageRecord(
				keyPackage: malformed, objects: [], relay: keyPackage.relay,
				counter: highest, signatures: keyPackage.signatures),
		]
		for (index, keyPackage) in keyPackages.enumerated() {
			var published = published
			published.keyPackages[.suite1] = keyPackage
			#expect(
				try plan([classical, first], over: published).counters
					== RecordCounters(2, 1), "KeyPackage \(index)")
			#expect(
				try plan(
					replacing: first.keyPackagePublication(), over: published
				).counters == RecordCounters(1, 1), "KeyPackage \(index)")
		}
	}

	@Test("The highest counter can be used, and nothing after it")
	func refusesExhaustedCounters() throws {
		let highest = RecordCounters.maximum
		let published = none.applying(try plan([genesis]))
		for counters in [RecordCounters(highest - 1, 1), RecordCounters(1, highest - 1)] {
			let last = try plan([genesis], over: published, counters: counters)
			#expect(max(last.counters.currentKey, last.counters.keyPackage) == highest)
			#expect(last.currentKey?.signedDescriptor() == genesis.descriptor)
			#expect(try isSigned(last.keyPackage, by: genesis))
			#expect(throws: RecordWriteError.countersExhausted) {
				try plan([genesis], over: published, counters: last.counters)
			}
		}
		for counters in [RecordCounters(.max, 1), RecordCounters(1, .max)] {
			#expect(throws: RecordWriteError.countersExhausted) {
				try plan([genesis], over: published, counters: counters)
			}
		}

		// A key record's counter doesn't matter where none is written.
		let keyPackage = try genesis.keyPackagePublication()
		#expect(
			try plan(
				replacing: keyPackage, over: published,
				counters: RecordCounters(highest, highest - 1)
			).counters == RecordCounters(highest, highest))
		for counter in [highest, .max] {
			#expect(throws: RecordWriteError.countersExhausted) {
				try plan(
					replacing: keyPackage, over: published,
					counters: RecordCounters(1, counter))
			}
		}
	}

	@Test(
		"Nothing is written to a repository with a record of a newer format or suite"
	)
	func refusesToReplaceNewerFormat() throws {
		let published = none.applying(try plan([genesis]))
		let (key, keyPackage) = (
			try #require(published.currentKeys[.suite1]),
			try #require(published.keyPackages[.suite1])
		)
		var newer = [published]
		newer[0].omitsNewerRecords = true
		for versions: [UInt16] in [[1, 2], [2]] {
			let signatures = Dictionary(
				uniqueKeysWithValues: versions.map { ($0, Data()) })
			for suite in [ProtocolSuite.suite1, .suite0] {
				var (newerKey, newerKeyPackage) = (published, published)
				newerKey.currentKeys[suite] = key.with(signatures: signatures)
				newerKeyPackage.keyPackages[suite] = keyPackage.with(
					signatures: signatures)
				newer += [newerKey, newerKeyPackage]
			}
		}
		try expectRefusals(.newerFormat, over: newer)
	}

	@Test(
		"Nothing is written while the repository has records of a suite the write leaves out"
	)
	func refusesToLeaveOutSuite() throws {
		let published = none.applying(try plan([genesis]))
		var (otherKey, otherKeyPackage) = (published, published)
		otherKey.currentKeys[.suite0] = published.currentKeys[.suite1]
		otherKeyPackage.keyPackages[.suite0] = published.keyPackages[.suite1]
		try expectRefusals(.notCurrent, over: [otherKey, otherKeyPackage])
	}
}

extension Identity {
	/// The declaration of this classical key.
	fileprivate var declaration: ClassicalDeclaration {
		ClassicalDeclaration(
			currentKey: Data([0x03]) + descriptor.key.rawRepresentation,
			recordJSON: Data("{}".utf8))
	}
}

extension RecordCounters {
	fileprivate init(_ currentKey: UInt64, _ keyPackage: UInt64) {
		self.init()
		self.currentKey = currentKey
		self.keyPackage = keyPackage
	}
}

extension PublishedRecords {
	/// Returns the records after a write.
	fileprivate func applying(_ plan: RecordWritePlan) -> Self {
		var records = self
		records.currentKeys[plan.suite] = plan.currentKey ?? records.currentKeys[plan.suite]
		records.keyPackages[plan.suite] = plan.keyPackage
		records.declaredKey = plan.declaration?.currentKey ?? records.declaredKey
		return records
	}
}
