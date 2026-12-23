import CommProtocolMLS
import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct KeyPackageRecordVectorTests {
	private struct Vector: Decodable {
		let name: String
		/// The encoded descriptor of the key that signs.
		let identityDescriptor: HexData
		let slimKeyPackageRef: HexData
		let relay: String
		let counter: UInt64
		/// By version number.
		let signatures: [String: HexData]
		let keyPackage: HexData
		let objects: [HexData]
	}

	@Test("A KeyPackage built by another implementation is valid, with the reference it gives")
	func acceptsKnownKeyPackages() throws {
		let vectors = try VectorFile.load("key-package-record", as: [Vector].self)
		#expect(vectors.count == 3)
		for vector in vectors {
			let descriptor = try StrictCBOR.decodeCanonical(
				IdentityDescriptor.self, from: vector.identityDescriptor.bytes)
			let reference = SlimKeyPackageRef(vector.slimKeyPackageRef.bytes)
			let signatures = try vector.signatures.map {
				(try #require(UInt16($0.key)), $0.value.bytes)
			}
			let record = KeyPackageRecord(
				keyPackage: vector.keyPackage.bytes,
				objects: vector.objects.map(\.bytes),
				relay: vector.relay, counter: vector.counter,
				signatures: Dictionary(uniqueKeysWithValues: signatures))

			#expect(
				try SlimKeyPackageRef(keyPackage: record.keyPackage) == reference,
				"\(vector.name)")
			let contents = try #require(
				KeyPackageValidator().validatedContents(
					of: record.keyPackage, resolvingFrom: record.objects),
				"\(vector.name)")
			#expect(contents.reference == reference, "\(vector.name)")
			let credential = try #require(contents.prejoinCredential, "\(vector.name)")
			#expect(
				credential.isSigned(by: descriptor, for: contents.leafKey),
				"\(vector.name)")
			#expect(
				record.isValid(under: descriptor, reference: reference),
				"\(vector.name)")
		}
	}
}
