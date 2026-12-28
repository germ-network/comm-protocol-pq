import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct CurrentKeyRecordTests {
	/// Records made by another implementation.
	struct Vector: Decodable {
		struct Hop: Decodable {
			let from: HexData
			let proof: HexData
		}

		let name: String
		let identityDescriptor: HexData
		let succession: [Hop]
		let did: String
		let counter: UInt64
		/// By version number. Those above 1 are placeholders.
		let signatures: [String: HexData]
		let versionsInput: HexData
		let chain: HexData
		/// The hash that the identity key signs.
		let message: HexData
	}

	private let genesis: Identity
	private let current: Identity
	/// From `genesis` to `current`.
	private let hops: [SuccessionHop]
	/// Publishes `current` with `hops`.
	private let record: CurrentKeyRecord

	init() throws {
		genesis = try Identity(seed: Data(repeating: 1, count: 32))
		let second = try genesis.successor(seed: 2)
		current = try second.successor(seed: 3)
		hops = [try genesis.hop(to: second), try second.hop(to: current)]
		record = try CurrentKeyRecord(
			descriptor: current.descriptor, hops: hops, counter: 7,
			signedBy: current.key)
	}

	private func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("key-record", as: [Vector].self)
		#expect(vectors.map(\.succession.count) == [0, 2, 1])
		#expect(vectors.map(\.signatures.count) == [1, 1, 4])
		return vectors
	}

	@Test("The versions and chain folds and the signed message match another implementation")
	func matchesKnownMessages() throws {
		for vector in try vectors() {
			let record = try CurrentKeyRecord(vector)
			let descriptor = try StrictCBOR.decodeCanonical(
				IdentityDescriptor.self, from: record.identityDescriptor)
			let suite = descriptor.key.suite
			let inputs = CurrentKeyRecord.signatureInputs(
				versions: record.signatures.keys.sorted(by: >),
				descriptor: descriptor, proofs: record.succession.map(\.proof),
				did: record.did, counter: record.counter)
			#expect(
				inputs.compactMap(\.fold).map { suite.hash(under: $0, over: $1) }
					== [vector.versionsInput.bytes, vector.chain.bytes],
				"\(vector.name)")
			#expect(
				suite.hash(under: .keyRecord, over: inputs) == vector.message.bytes,
				"\(vector.name)")
		}
	}

	@Test("A record signed by another implementation gives its signed descriptor")
	func acceptsKnownRecords() throws {
		for vector in try vectors() {
			let descriptor = try #require(
				try CurrentKeyRecord(vector).signedDescriptor(), "\(vector.name)")
			#expect(
				try StrictCBOR.encode(descriptor) == vector.identityDescriptor.bytes
			)
		}
	}

	@Test("A record's successions decode to the hops that lead to its descriptor")
	func decodesHops() throws {
		for vector in try vectors() {
			let record = try CurrentKeyRecord(vector)
			let hops = try record.hops
			#expect(
				hops.areValid(leadingTo: try #require(record.signedDescriptor())),
				"\(vector.name)")
			let encoded = try hops.map {
				CurrentKeyRecord.Hop(
					from: try StrictCBOR.encode($0.predecessor),
					proof: try StrictCBOR.encode($0.proof))
			}
			#expect(encoded == record.succession, "\(vector.name)")
		}
	}

	@Test("A malformed descriptor or proof does not decode")
	func rejectsMalformedObjects() throws {
		// A trailing byte, and an unknown last key. The signature covers neither, since it is
		// over the descriptor's fields.
		func malformed(_ map: Data) throws -> [Data] {
			let head = try #require(map.first)
			return [
				map + [0], Data([head + 1]) + map.dropFirst() + [0x17, 0xf6],
			]
		}

		for descriptor in try malformed(record.identityDescriptor) {
			#expect(
				record.with(identityDescriptor: descriptor).signedDescriptor()
					== nil)
		}
		let hop = record.succession[0]
		let hops =
			try malformed(hop.from).map {
				CurrentKeyRecord.Hop(from: $0, proof: hop.proof)
			}
			+ malformed(hop.proof).map {
				CurrentKeyRecord.Hop(from: hop.from, proof: $0)
			}
		for (index, hop) in hops.enumerated() {
			#expect(throws: (any Error).self, "\(index)") {
				try record.with(succession: [hop, record.succession[1]]).hops
			}
		}
	}

	@Test("A record made here carries the descriptor and hops, and verifies")
	func signsRecords() throws {
		#expect(record.signedDescriptor() == current.descriptor)
		#expect(try record.hops == hops)
		#expect(record.did == aliceDID)
		#expect(record.counter == 7)
		#expect(record.signatures.keys.sorted() == [1])
	}

	@Test(
		"Changing any signed field, or adding or removing a signature field, breaks the signature"
	)
	func signatureCoversEveryField() throws {
		let sameKey = try Identity(
			seed: Data(repeating: 3, count: 32),
			lineage: current.descriptor.lineageID, depth: 2, authority: bobDID)
		#expect(sameKey.descriptor.key == current.descriptor.key)
		let known = try CurrentKeyRecord(#require(try vectors().last))
		var fewerSignatures = known.signatures
		#expect(fewerSignatures.removeValue(forKey: 256) != nil)

		let changed = [
			record.with(
				identityDescriptor: try StrictCBOR.encode(sameKey.descriptor)),
			record.with(succession: [record.succession[1]]),
			record.with(succession: record.succession.reversed()),
			record.with(did: bobDID),
			record.with(counter: 6),
			record.with(counter: 8),
			record.with(signatures: record.signatures.merging([2: Data()]) { $1 }),
			known.with(signatures: fewerSignatures),
		]
		for (index, changed) in changed.enumerated() {
			#expect(changed.signedDescriptor() == nil, "\(index)")
		}
	}

	@Test("A record without a version-1 signature is not signed")
	func requiresKnownVersion() throws {
		let inputs = CurrentKeyRecord.signatureInputs(
			versions: [2], descriptor: current.descriptor,
			proofs: record.succession.map(\.proof), did: record.did,
			counter: record.counter)
		let signature = try current.key.signature(under: .keyRecord, over: inputs)
		#expect(record.with(signatures: [2: signature]).signedDescriptor() == nil)
	}

	@Test("A record of a suite-0 key is not signed, whatever its signature")
	func rejectsSuite0() throws {
		let record = try CurrentKeyRecord.suite0(
			seed: Data(repeating: 1, count: 32), counter: 1)
		#expect(record.signedDescriptor() == nil)
	}

	@Test(
		"A record whose counter JSON can't hold exactly is not signed, whatever its signature"
	)
	func rejectsCounterOutOfRange() throws {
		func signed(counter: UInt64) throws -> CurrentKeyRecord {
			try CurrentKeyRecord(
				descriptor: genesis.descriptor, hops: [], counter: counter,
				signedBy: genesis.key)
		}
		#expect(try signed(counter: 1 << 53).signedDescriptor() == nil)
		#expect(
			try signed(counter: (1 << 53) - 1).signedDescriptor() == genesis.descriptor)
	}
}

extension Identity {
	/// Returns the hop from this identity to `successor`.
	func hop(to successor: Identity) throws -> SuccessionHop {
		SuccessionHop(predecessor: descriptor, proof: try proof(to: successor))
	}
}

extension HashInput {
	/// The label and elements of a list.
	var fold: (Label, [HashInput])? {
		if case .list(let label, let elements) = self { (label, elements) } else { nil }
	}
}

extension [UInt16: Data] {
	/// The signatures of a vector file, whose JSON keys are strings.
	init(_ signatures: [String: HexData]) throws {
		self = Dictionary(
			uniqueKeysWithValues: try signatures.map {
				(try #require(UInt16($0)), $1.bytes)
			})
	}
}

extension CurrentKeyRecord {
	fileprivate init(_ vector: CurrentKeyRecordTests.Vector) throws {
		self.init(
			identityDescriptor: vector.identityDescriptor.bytes,
			succession: vector.succession.map {
				Hop(from: $0.from.bytes, proof: $0.proof.bytes)
			},
			did: try #require(DID(vector.did)), counter: vector.counter,
			signatures: try .init(vector.signatures))
	}

	/// Returns the record of the suite-0 key that `seed` determines, with a good signature.
	static func suite0(seed: Data, counter: UInt64) throws -> Self {
		let descriptor = try Identity(seed: seed, suite: .suite0).descriptor
		let did = descriptor.claim.did
		let inputs = signatureInputs(
			versions: [1], descriptor: descriptor, proofs: [], did: did,
			counter: counter)
		return Self(
			identityDescriptor: try StrictCBOR.encode(descriptor), succession: [],
			did: did, counter: counter,
			signatures: [
				1: try suite0Signature(seed: seed, under: .keyRecord, over: inputs)
			])
	}

	/// Returns this record with other fields under the same signatures, unless they change too.
	func with(
		identityDescriptor: Data? = nil, succession: [Hop]? = nil, did: DID? = nil,
		counter: UInt64? = nil, signatures: [UInt16: Data]? = nil
	) -> Self {
		Self(
			identityDescriptor: identityDescriptor ?? self.identityDescriptor,
			succession: succession ?? self.succession, did: did ?? self.did,
			counter: counter ?? self.counter, signatures: signatures ?? self.signatures)
	}
}
