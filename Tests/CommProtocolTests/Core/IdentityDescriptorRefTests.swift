import Foundation
import Testing

@testable import CommProtocol

struct IdentityDescriptorRefTests {
	@Test("Only 34 bytes that start with a supported suite are a reference")
	func acceptsOnlyItsOwnForm() throws {
		let digest = Data(1...32)
		for (number, suite) in [(UInt8(0), ProtocolSuite.suite0), (1, .suite1)] {
			let bytes = Data([0, number]) + digest
			for input in [bytes, bytes.asSlice] {
				let reference = try #require(IdentityDescriptorRef(input))
				#expect(reference.suite == suite)
				#expect(reference.digest == digest)
				#expect(reference.bytes == bytes)

				let encoded = try StrictCBOR.encode(reference)
				#expect(encoded == CBORItem.bytes(bytes).encoding)
				#expect(
					try StrictCBOR.decodeCanonical(
						IdentityDescriptorRef.self, from: encoded)
						== reference)
			}
		}

		let good = Data([0, 1]) + digest
		let malformed = [
			Data(), good.prefix(1), good.prefix(2), good.prefix(33), good + [0],
			Data([0, 2]) + digest, Data([1, 0]) + digest, Data([1, 1]) + digest,
		]
		for bytes in malformed {
			#expect(IdentityDescriptorRef(bytes) == nil)
			#expect(throws: DecodingError.self) {
				try StrictCBOR.decode(
					IdentityDescriptorRef.self,
					from: CBORItem.bytes(bytes).encoding)
			}
		}
	}

	@Test("A reference resolves only to the well-formed descriptor it names")
	func resolvesOnlyWhatItNames() throws {
		let vectors = try IdentityDescriptorTests.vectors()
		for vector in vectors {
			let descriptor = try vector.descriptor()
			let reference = try #require(IdentityDescriptorRef(vector.reference.bytes))
			#expect(reference.descriptor(from: vector.encoded.bytes) == descriptor)
			#expect(
				reference.descriptor(from: vector.encoded.bytes.asSlice)
					== descriptor)
			for other in vectors where other.name != vector.name {
				#expect(reference.descriptor(from: other.encoded.bytes) == nil)
			}
			#expect(reference.descriptor(from: Data()) == nil)
			#expect(reference.descriptor(from: Data("garbage".utf8)) == nil)
		}

		// None of these changes a hashed input.
		let genesis = try #require(vectors.first)
		let reference = try #require(IdentityDescriptorRef(genesis.reference.bytes))
		let fields = genesis.fields
		#expect(CBORItem.sortedMap(fields).encoding == genesis.encoded.bytes)
		for (key, item) in [
			(6, CBORItem.text("")), (6, .undefined), (6, nil), (7, .null),
		] {
			var changed = fields
			changed[key] = item
			#expect(
				reference.descriptor(from: CBORItem.sortedMap(changed).encoding)
					== nil)
		}
	}
}
