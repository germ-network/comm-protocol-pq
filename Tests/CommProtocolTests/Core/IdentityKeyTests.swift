import Crypto
import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct IdentityKeyTests {
	struct Vector: Decodable {
		let suite: UInt16
		let scheme: UInt16
		let seed: HexData
		let publicKey: HexData
		let label: String
		let inputs: [HexData]
		let signature: HexData
	}

	@Test("A seed gives the same public key as in another implementation")
	func derivesTheKnownPublicKey() throws {
		Issue.record("unimplemented")
	}

	@Test("Signatures from another implementation verify")
	func verifiesKnownSignatures() throws {
		Issue.record("unimplemented")
	}

	@Test("A signature verifies only for its own key, label, inputs and bytes")
	func signatureIsBoundToWhatItCovers() throws {
		Issue.record("unimplemented")
	}

	@Test("An ML-DSA signature with an empty context is rejected")
	func rejectsEmptyContext() throws {
		Issue.record("unimplemented")
	}

	@Test("A suite-0 signature over the hash without the prefix is rejected")
	func rejectsUnprefixedEd25519() throws {
		Issue.record("unimplemented")
	}

	@Test("A small-order suite-0 key is well formed but verifies nothing")
	func rejectsSmallOrderSuite0Key() throws {
		Issue.record("unimplemented")
	}

	@Test("A key needs an algorithm of its suite, and the right length")
	func rejectsMalformedKeys() {
		Issue.record("unimplemented")
	}
}
