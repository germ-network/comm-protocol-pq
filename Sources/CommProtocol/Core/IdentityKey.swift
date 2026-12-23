import Crypto
import Foundation

/// The public half of an identity key, with the suite whose rules it signs by.
public struct IdentityVerifyingKey: Hashable, Sendable {
	/// The suite whose hash and labels this key's signatures use.
	public let suite: ProtocolSuite
	/// The key's algorithm, one of the suite's set.
	public let scheme: SignatureScheme
	/// The public key in the encoding its algorithm defines.
	public let rawRepresentation: Data

	/// Creates a key from its encoding, or returns `nil` if `scheme` is not in the suite's
	/// set or `rawRepresentation` does not have the length `scheme` fixes.
	///
	/// These are the conditions a well-formed descriptor sets on its key. An Ed25519 key
	/// that meets them can still be one that verifies nothing.
	public init?(suite: ProtocolSuite, scheme: SignatureScheme, rawRepresentation: Data) {
		fatalError("unimplemented")
	}

	/// Returns whether `signature` is this key's signature, under `label`, over `inputs`.
	func isValidSignature(
		_ signature: Data, under label: Label, over inputs: [HashInput]
	) -> Bool {
		fatalError("unimplemented")
	}
}

/// An identity key that can sign.
public struct IdentitySigningKey: Sendable {
	private enum PrivateKey {
		case ed25519(Curve25519.Signing.PrivateKey)
		case mlDSA65(MLDSA65.PrivateKey)
	}

	/// The public half of this key.
	public let verifyingKey: IdentityVerifyingKey
	private let privateKey: PrivateKey

	/// Creates the key that `seed` determines, or returns `nil` if `scheme` is not in the
	/// suite's set or `seed` is not 32 bytes.
	///
	/// - Parameter seed: For a new key, 32 bytes from a cryptographically secure random
	///   source. For Ed25519 this is the private key of RFC 8032, and for ML-DSA the seed ξ
	///   of FIPS 204.
	public init?(suite: ProtocolSuite, scheme: SignatureScheme, seed: some ContiguousBytes) {
		fatalError("unimplemented")
	}

	/// Returns a signature under `label` over `inputs`: `Sign(sk, label; inputs)` of spec
	/// section 4.1.
	func signature(under label: Label, over inputs: [HashInput]) throws -> Data {
		fatalError("unimplemented")
	}
}
