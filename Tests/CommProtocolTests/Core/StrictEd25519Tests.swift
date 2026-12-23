import Crypto
import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct StrictEd25519Tests {
	struct Vector: Decodable {
		enum CodingKeys: String, CodingKey {
			case message, signature
			case publicKey = "pub_key"
		}

		let message: HexData
		let publicKey: HexData
		let signature: HexData
	}

	// cases.json of https://github.com/novifinancial/ed25519-speccheck at 6551933.
	@Test("Of the ed25519-speccheck cases, only 2 and 3 are valid")
	func matchesSpeccheck() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Every encoding of a small-order key is rejected, though its signature satisfies the equation"
	)
	func rejectsSmallOrderKeys() throws {
		Issue.record("unimplemented")
	}

	@Test("An encoding is canonical only with y below p, and no sign when x is 0")
	func recognisesCanonicalEncodings() {
		Issue.record("unimplemented")
	}
}
