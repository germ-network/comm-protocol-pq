import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct SuccessionProofTests {
	/// Proofs made by another implementation.
	struct Vector: Decodable {
		let name: String
		/// Makes the key that hands off.
		let fromSeed: HexData
		/// The encoded descriptor of that key.
		let fromDescriptor: HexData
		/// Makes the key that takes over.
		let toSeed: HexData
		let toDescriptor: HexData
		/// The hash that both keys sign.
		let message: HexData
		let encoded: HexData
		let proofHash: HexData

		var from: IdentityDescriptor {
			get throws { try Self.descriptor(fromDescriptor) }
		}

		var to: IdentityDescriptor {
			get throws { try Self.descriptor(toDescriptor) }
		}

		private static func descriptor(_ encoded: HexData) throws -> IdentityDescriptor {
			try StrictCBOR.decodeCanonical(IdentityDescriptor.self, from: encoded.bytes)
		}
	}

	private func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("succession", as: [Vector].self)
		#expect(try vectors.map { try $0.from.depth } == [0, 1])
		return vectors
	}

	private let genesis: Identity
	/// The successor of `genesis`, so its reference is not its lineage id.
	private let second: Identity

	init() throws {
		genesis = try Identity(seed: Data(repeating: 1, count: 32))
		second = try genesis.successor(seed: 2)
	}

	private func isValid(from predecessor: Identity, to successor: Identity) throws -> Bool {
		try predecessor.proof(to: successor)
			.isValid(from: predecessor.descriptor, to: successor.descriptor)
	}

	@Test("What both keys sign, and the proof hash, match another implementation")
	func matchesKnownMessagesAndHashes() throws {
		for vector in try vectors() {
			let inputs = SuccessionProof.signatureInputs(
				from: try vector.from.reference, to: try vector.to.reference)
			#expect(
				ProtocolSuite.suite1.hash(under: .succession, over: inputs)
					== vector.message.bytes, "\(vector.name)")
			let proof = try StrictCBOR.decodeCanonical(
				SuccessionProof.self, from: vector.encoded.bytes)
			#expect(try proof.proofHash == vector.proofHash.bytes, "\(vector.name)")
		}
	}

	@Test("Proofs from another implementation decode, are valid and encode back")
	func acceptsKnownProofs() throws {
		for vector in try vectors() {
			let proof = try StrictCBOR.decodeCanonical(
				SuccessionProof.self, from: vector.encoded.bytes.asSlice)
			#expect(try proof.from == vector.from.reference)
			#expect(try proof.to == vector.to.reference)
			#expect(proof.fromSignature.startIndex == 0)
			#expect(proof.toSignature.startIndex == 0)
			#expect(
				try proof.isValid(from: vector.from, to: vector.to),
				"\(vector.name)")
			#expect(try StrictCBOR.encode(proof) == vector.encoded.bytes)
		}
	}

	@Test("A proof signed here is valid, from a genesis, a successor or a suite-0 descriptor")
	func signsValidProofs() throws {
		func signed(
			from predecessor: IdentityDescriptor, _ predecessorKey: IdentitySigningKey,
			to successor: IdentityDescriptor, _ successorKey: IdentitySigningKey
		) throws -> SuccessionProof {
			let proof = try #require(
				try SuccessionProof(
					from: predecessor, signedBy: predecessorKey,
					to: successor, signedBy: successorKey))
			#expect(proof.isValid(from: predecessor, to: successor))
			return proof
		}
		func key(_ seed: HexData) throws -> IdentitySigningKey {
			try #require(
				IdentitySigningKey(
					suite: .suite1, scheme: .mldsa65, seed: seed.bytes))
		}

		for vector in try vectors() {
			let proof = try signed(
				from: vector.from, key(vector.fromSeed),
				to: vector.to, key(vector.toSeed))
			let known = try StrictCBOR.decodeCanonical(
				SuccessionProof.self, from: vector.encoded.bytes)
			#expect(proof.from == known.from)
			#expect(proof.to == known.to)
		}

		let named = try genesis.successor(seed: 2, authority: bobDID)
		let third = try named.successor(seed: 3)
		_ = try signed(from: named.descriptor, named.key, to: third.descriptor, third.key)

		let known = try #require(
			try IdentityDescriptorTests.vectors().first { $0.suite == 0 }
		).descriptor()
		let suite0 = try Identity(seed: Data(0..<32), suite: .suite0, claim: known.claim)
		#expect(suite0.descriptor == known)
		let migrated = try suite0.successor(seed: 2)
		let proof = try signed(
			from: known, suite0.key, to: migrated.descriptor, migrated.key)
		#expect(proof.fromSignature.count == 64)
	}

	@Test("A proof is not valid for a descriptor other than the two it names")
	func isValidOnlyForTheDescriptorsItNames() throws {
		let third = try second.successor(seed: 3)
		let proof = try second.proof(to: third)
		#expect(proof.isValid(from: second.descriptor, to: third.descriptor))

		let otherSecond = try genesis.successor(seed: 2, authority: bobDID)
		let otherThird = try second.successor(seed: 3, authority: bobDID)
		#expect(!proof.isValid(from: otherSecond.descriptor, to: third.descriptor))
		#expect(!proof.isValid(from: second.descriptor, to: otherThird.descriptor))
	}

	@Test("A successor that names another lineage, or none, is rejected")
	func successorStaysInTheLineage() throws {
		let other = LineageID(
			genesis: try Identity(seed: Data(repeating: 9, count: 32)).descriptor
				.reference)
		let notGenesis = LineageID(genesis: second.descriptor.reference)
		#expect(try isValid(from: second, to: second.successor(seed: 3)))
		#expect(try !isValid(from: genesis, to: genesis.successor(seed: 3, lineage: other)))
		for lineage in [other, notGenesis] {
			#expect(
				try !isValid(
					from: second,
					to: second.successor(seed: 3, lineage: lineage)))
		}
		let unrelated = try Identity(seed: Data(repeating: 3, count: 32))
		for predecessor in [genesis, second] {
			#expect(try !isValid(from: predecessor, to: unrelated))
		}
	}

	@Test("A successor at any depth but the next is rejected")
	func successorIsOneDeeper() throws {
		let fifth = try genesis.successor(seed: 5, depth: 5)
		#expect(try isValid(from: fifth, to: fifth.successor(seed: 6, depth: 6)))
		for depth: UInt64 in [5, 4, 7] {
			#expect(
				try !isValid(
					from: fifth, to: fifth.successor(seed: 6, depth: depth)),
				"\(depth)")
		}

		let last = try genesis.successor(seed: 5, depth: .max)
		for depth: UInt64 in [1, .max] {
			#expect(
				try !isValid(from: last, to: last.successor(seed: 6, depth: depth)),
				"\(depth)")
		}
	}

	@Test("A successor that claims another identity is rejected")
	func successorKeepsTheClaim() throws {
		let renamed = try second.successor(seed: 3, claim: .atproto(bobDID))
		#expect(try !isValid(from: second, to: renamed))
	}

	@Test("A suite-0 descriptor is not a successor of any other")
	func suite0IsNeverASuccessor() throws {
		let suite0 = try Identity(seed: Data(repeating: 3, count: 32), suite: .suite0)
		let otherSuite0 = try Identity(seed: Data(repeating: 4, count: 32), suite: .suite0)
		#expect(try isValid(from: suite0, to: suite0.successor(seed: 2)))
		for predecessor in [genesis, second, otherSuite0] {
			#expect(try !isValid(from: predecessor, to: suite0))
		}
	}

	@Test("A proof without a good signature by each of its two keys is rejected")
	func needsBothSignatures() throws {
		let good = try genesis.proof(to: second)
		func isValid(_ fromSignature: Data, _ toSignature: Data) -> Bool {
			SuccessionProof(
				from: good.from, to: good.to,
				fromSignature: fromSignature, toSignature: toSignature
			).isValid(from: genesis.descriptor, to: second.descriptor)
		}
		func bad(_ signature: Data, by key: IdentitySigningKey) throws -> [Data] {
			var flipped = signature
			flipped[flipped.count / 2] ^= 1
			let third = try second.successor(seed: 3)
			let inputs = SuccessionProof.signatureInputs(from: good.from, to: good.to)
			let swapped = SuccessionProof.signatureInputs(from: good.to, to: good.from)
			return [
				flipped, signature.dropLast(), Data(),
				try third.key.signature(under: .succession, over: inputs),
				try key.signature(under: .succession, over: swapped),
				try key.signature(under: .successionProof, over: inputs),
			]
		}

		#expect(isValid(good.fromSignature, good.toSignature))
		#expect(!isValid(good.toSignature, good.fromSignature))
		for (index, bad) in try bad(good.fromSignature, by: genesis.key).enumerated() {
			#expect(!isValid(bad, good.toSignature), "from \(index)")
		}
		for (index, bad) in try bad(good.toSignature, by: second.key).enumerated() {
			#expect(!isValid(good.fromSignature, bad), "to \(index)")
		}
	}

	@Test(
		"A proof is not made with another descriptor's key, nor for a descriptor that does not follow"
	)
	func refusesToSignInvalidSuccessions() throws {
		func isMade(
			with predecessorKey: IdentitySigningKey? = nil, to successor: Identity,
			by successorKey: IdentitySigningKey? = nil
		) throws -> Bool {
			try SuccessionProof(
				from: second.descriptor, signedBy: predecessorKey ?? second.key,
				to: successor.descriptor, signedBy: successorKey ?? successor.key)
				!= nil
		}

		let third = try second.successor(seed: 3)
		#expect(try isMade(to: third))
		#expect(try !isMade(with: genesis.key, to: third))
		#expect(try !isMade(to: third, by: genesis.key))
		let lineage = LineageID(genesis: second.descriptor.reference)
		#expect(try !isMade(to: second.successor(seed: 3, lineage: lineage)))
		#expect(try !isMade(to: second.successor(seed: 3, depth: 3)))
		#expect(try !isMade(to: second.successor(seed: 3, claim: .atproto(bobDID))))
	}

	@Test("Unknown keys, missing keys and any other encoding of a proof are rejected")
	func rejectsOtherEncodings() throws {
		// Bytes that are also text, so that nothing but its type can fail a text string in
		// their place.
		let reference = "\u{0}\u{1}" + String(repeating: "d", count: 32)
		let signature = "signature"
		let bytes = Data(reference.utf8)
		let good: [Int: CBORItem] = [
			1: .bytes(bytes), 2: .bytes(bytes),
			3: .bytes(Data(signature.utf8)), 4: .bytes(Data(signature.utf8)),
		]
		#expect(throws: Never.self) {
			try StrictCBOR.decodeCanonical(
				SuccessionProof.self, from: CBORItem.sortedMap(good).encoding)
		}

		var malformed = (1...4).map { number in good.filter { $0.key != number } }
		malformed += [3, 4].map { good.merging([$0: .text(signature)]) { $1 } }
		for number in [1, 2] {
			let others: [CBORItem] = [
				.text(reference), .bytes(bytes.dropLast()), .bytes(bytes + [0]),
				.bytes(Data([0, 2]) + bytes.dropFirst(2)),
			]
			malformed += others.map { good.merging([number: $0]) { $1 } }
		}
		// Key 4 by its field's name, which sorts last too.
		let spelledOut =
			Data([0xa4])
			+ CBORItem.sortedMap(good.filter { $0.key != 4 }).encoding.dropFirst()
			+ CBORItem.text("toSignature").encoding
			+ CBORItem.bytes(Data(signature.utf8)).encoding
		// `decodeCanonical` would also catch a value that decoding had altered.
		let rejected = malformed.map { CBORItem.sortedMap($0).encoding } + [spelledOut]
		for (index, encoding) in rejected.enumerated() {
			#expect(throws: DecodingError.self, "malformed \(index)") {
				try StrictCBOR.decode(SuccessionProof.self, from: encoding)
			}
		}

		let changes: [[Int: CBORItem]] = [
			[5: .null], [-1: .null],
			// The length 9 in two bytes.
			[4: .encoded(Data([0x58, 9]) + Data(signature.utf8))],
		]
		var encodings = changes.map {
			CBORItem.sortedMap(good.merging($0) { $1 }).encoding
		}
		encodings.append(
			CBORItem.map(good.sorted { $0.key > $1.key }.map { ($0, $1) }).encoding)
		encodings.append(CBORItem.sortedMap(good).encoding + [0])
		for (index, encoding) in encodings.enumerated() {
			#expect(throws: (any Error).self, "encoding \(index)") {
				try StrictCBOR.decodeCanonical(SuccessionProof.self, from: encoding)
			}
		}
	}
}
