import Crypto
import Foundation

extension Curve25519.Signing.PublicKey {
	/// Returns whether `signature` is valid for `message` by the rules of spec section 4.1,
	/// under which "every verifier reaches the same answer".
	///
	/// `isValidSignature` alone accepts some keys of small order.
	func isStrictlyValidSignature(_ signature: Data, for message: Data) -> Bool {
		fatalError("unimplemented")
	}

	/// Returns whether RFC 8032 section 5.1.3 decodes `encoding`, leaving aside whether any
	/// point has its y-coordinate.
	static func isCanonicalPointEncoding(_ encoding: Data) -> Bool {
		fatalError("unimplemented")
	}
}
