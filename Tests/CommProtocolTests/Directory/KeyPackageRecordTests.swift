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

	@Test("The versions fold and the signed message match another implementation")
	func matchesKnownMessages() throws {
		Issue.record("unimplemented")
	}

	@Test("A record signed by another implementation verifies")
	func acceptsKnownRecords() throws {
		Issue.record("unimplemented")
	}

	@Test("A record made here carries what it publishes, and verifies")
	func signsRecords() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Changing any signed field, the KeyPackage reference, the repository or the signature fields breaks the signature"
	)
	func signatureCoversEveryField() throws {
		Issue.record("unimplemented")
	}

	@Test("A record without a version-1 signature is not signed")
	func requiresKnownVersion() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A record whose counter JSON can't hold exactly is not signed, whatever its signature"
	)
	func rejectsCounterOutOfRange() throws {
		Issue.record("unimplemented")
	}

	@Test("A publication needs the descriptor's own key, and never one of suite 0")
	func refusesOtherKeys() throws {
		Issue.record("unimplemented")
	}
}
