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

	@Test("The versions and chain folds and the signed message match another implementation")
	func matchesKnownMessages() throws {
		Issue.record("unimplemented")
	}

	@Test("A record signed by another implementation gives its signed descriptor")
	func acceptsKnownRecords() throws {
		Issue.record("unimplemented")
	}

	@Test("A record's successions decode to the hops that lead to its descriptor")
	func decodesHops() throws {
		Issue.record("unimplemented")
	}

	@Test("A malformed descriptor or proof does not decode")
	func rejectsMalformedObjects() throws {
		Issue.record("unimplemented")
	}

	@Test("A record made here carries the descriptor and hops, and verifies")
	func signsRecords() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Changing any signed field, or adding or removing a signature field, breaks the signature"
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
}
