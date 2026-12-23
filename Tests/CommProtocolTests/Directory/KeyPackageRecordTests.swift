import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct KeyPackageRecordTests {
	/// Signatures made by another implementation.
	struct Vector: Decodable {
		let name: String
		/// The DID whose repository holds the record.
		let repository: String
		/// The encoded descriptor of the key that signs.
		let identityDescriptor: HexData
		let slimKeyPackageRef: HexData
		let relay: String
		let counter: UInt64
		/// By version number. Those above 1 are placeholders.
		let signatures: [String: HexData]
		let versionsInput: HexData
		/// The hash that the identity key signs.
		let message: HexData
	}

	private let identity: Identity
	private let reference = SlimKeyPackageRef(Data(repeating: 5, count: 32))
	private let record: KeyPackageRecord

	init() throws {
		identity = try Identity(seed: Data(repeating: 1, count: 32))
		record = try KeyPackageRecord(
			identity.keyPackagePublication(Data("key package".utf8)),
			reference: reference, counter: 7)
	}

	private func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("key-package-record", as: [Vector].self)
		#expect(vectors.map(\.signatures.count) == [1, 1, 4])
		return vectors
	}

	private func isSigned(_ record: KeyPackageRecord) -> Bool {
		record.isSigned(by: identity.descriptor, reference: reference, in: aliceDID)
	}

	@Test("The versions fold and the signed message match another implementation")
	func matchesKnownMessages() throws {
		for vector in try vectors() {
			let descriptor = try vector.descriptor
			let suite = descriptor.key.suite
			let inputs = KeyPackageRecord.signatureInputs(
				versions: try vector.record.signatures.keys.sorted(by: >),
				descriptor: descriptor, reference: vector.reference,
				relay: vector.relay, counter: vector.counter,
				repository: try vector.did)
			#expect(
				inputs.compactMap(\.fold).map { suite.hash(under: $0, over: $1) }
					== [vector.versionsInput.bytes], "\(vector.name)")
			#expect(
				suite.hash(under: .keyPackageRecord, over: inputs)
					== vector.message.bytes, "\(vector.name)")
		}
	}

	@Test("A record signed by another implementation verifies")
	func acceptsKnownRecords() throws {
		for vector in try vectors() {
			#expect(
				try vector.record.isSigned(
					by: vector.descriptor, reference: vector.reference,
					in: vector.did), "\(vector.name)")
		}
	}

	@Test("A record made here carries what it publishes, and verifies")
	func signsRecords() throws {
		#expect(isSigned(record))
		#expect(record.keyPackage == Data("key package".utf8))
		#expect(record.objects == [Data("object".utf8)])
		#expect(record.relay == "relay.example.com")
		#expect(record.counter == 7)
		#expect(record.signatures.keys.sorted() == [1])
	}

	@Test(
		"Changing any signed field, the KeyPackage reference, the repository or the signature fields breaks the signature"
	)
	func signatureCoversEveryField() throws {
		let changed = [
			record.with(relay: "relay.example.org"),
			record.with(counter: 6),
			record.with(counter: 8),
			record.with(signatures: record.signatures.merging([2: Data()]) { $1 }),
		]
		for (index, changed) in changed.enumerated() {
			#expect(!isSigned(changed), "\(index)")
		}

		let sameKey = try Identity(seed: Data(repeating: 1, count: 32), authority: bobDID)
		#expect(sameKey.descriptor.key == identity.descriptor.key)
		#expect(
			!record.isSigned(
				by: sameKey.descriptor, reference: reference, in: aliceDID))
		#expect(
			!record.isSigned(
				by: identity.descriptor,
				reference: SlimKeyPackageRef(Data(repeating: 6, count: 32)),
				in: aliceDID))
		#expect(
			!record.isSigned(by: identity.descriptor, reference: reference, in: bobDID))

		let known = try #require(try vectors().last)
		var fewerSignatures = try known.record.signatures
		#expect(fewerSignatures.removeValue(forKey: 256) != nil)
		#expect(
			try !known.record.with(signatures: fewerSignatures).isSigned(
				by: known.descriptor, reference: known.reference, in: known.did))
	}

	@Test("A record without a version-1 signature is not signed")
	func requiresKnownVersion() throws {
		let inputs = KeyPackageRecord.signatureInputs(
			versions: [2], descriptor: identity.descriptor, reference: reference,
			relay: record.relay, counter: record.counter, repository: aliceDID)
		let signature = try identity.key.signature(under: .keyPackageRecord, over: inputs)
		#expect(!isSigned(record.with(signatures: [2: signature])))
	}

	@Test(
		"A record whose counter JSON can't hold exactly is not signed, whatever its signature"
	)
	func rejectsCounterOutOfRange() throws {
		func signed(counter: UInt64) throws -> KeyPackageRecord {
			try KeyPackageRecord(
				identity.keyPackagePublication(), reference: reference,
				counter: counter)
		}
		#expect(try !isSigned(signed(counter: 1 << 53)))
		#expect(try isSigned(signed(counter: (1 << 53) - 1)))
	}

	@Test("A reference to a KeyPackage is stored as one byte string")
	func storesReferenceAsBytes() throws {
		let reference = SlimKeyPackageRef(Data([1, 2]))
		#expect(try StrictCBOR.encode(reference) == Data([0x42, 1, 2]))
		#expect(
			try StrictCBOR.decode(SlimKeyPackageRef.self, from: Data([0x42, 1, 2]))
				== reference)
		#expect(throws: (any Error).self) {
			try StrictCBOR.decode(
				SlimKeyPackageRef.self, from: Data([0x62, 0x61, 0x62]))
		}
	}

	@Test("A publication needs the descriptor's own key, and never one of suite 0")
	func refusesOtherKeys() throws {
		func isMade(_ descriptor: IdentityDescriptor, by key: IdentitySigningKey) -> Bool {
			KeyPackagePublication(
				keyPackage: Data(), objects: [], relay: "relay.example.com",
				descriptor: descriptor, signingKey: key) != nil
		}
		let other = try identity.successor(seed: 2)
		let classical = try Identity(seed: Data(repeating: 1, count: 32), suite: .suite0)
		#expect(isMade(identity.descriptor, by: identity.key))
		#expect(!isMade(identity.descriptor, by: other.key))
		#expect(!isMade(classical.descriptor, by: classical.key))
	}
}

extension KeyPackageRecordTests.Vector {
	fileprivate var descriptor: IdentityDescriptor {
		get throws {
			try StrictCBOR.decodeCanonical(
				IdentityDescriptor.self, from: identityDescriptor.bytes)
		}
	}

	fileprivate var reference: SlimKeyPackageRef { SlimKeyPackageRef(slimKeyPackageRef.bytes) }

	fileprivate var did: DID {
		get throws { try #require(DID(repository)) }
	}

	/// The record, without the KeyPackage, which the signature covers by its reference.
	fileprivate var record: KeyPackageRecord {
		get throws {
			KeyPackageRecord(
				keyPackage: Data(), objects: [], relay: relay, counter: counter,
				signatures: try .init(signatures))
		}
	}
}

extension Identity {
	/// Returns a publication of `keyPackage` under this identity.
	func keyPackagePublication(_ keyPackage: Data = Data()) throws -> KeyPackagePublication {
		try #require(
			KeyPackagePublication(
				keyPackage: keyPackage, objects: [Data("object".utf8)],
				relay: "relay.example.com", descriptor: descriptor, signingKey: key)
		)
	}
}

extension KeyPackageRecord {
	/// Returns this record with other fields under the same signatures, unless they change too.
	func with(
		relay: String? = nil, counter: UInt64? = nil, signatures: [UInt16: Data]? = nil
	) -> Self {
		Self(
			keyPackage: keyPackage, objects: objects, relay: relay ?? self.relay,
			counter: counter ?? self.counter, signatures: signatures ?? self.signatures)
	}
}
