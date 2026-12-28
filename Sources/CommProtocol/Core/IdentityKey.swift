import Crypto
import Foundation

/// The predecessor protocol signs some untagged messages with the same Ed25519 key,
/// this prefix separates them from our only use  - to succeed to the PQ key (spec section 4.1).
/// This prefix is sufficient for the cutover from classical, the existing
/// uses were surveyed and can't construct this prefix
private let suite0SignPrefix = Data("comm-protocol/suite0-sign/1".utf8)

/// Separation context for signatures made with the identity key (spec section 4.1).
private let mldsaContext = Data("comm-protocol/1".utf8)

/// The public half of an identity key, naming its suite and scheme
public struct IdentityVerifyingKey: Hashable, Sendable {
	/// The suite whose hash and labels this key's signatures use.
	public let suite: ProtocolSuite
	/// The key's algorithm, one of the suite's set.
	public let scheme: SignatureScheme
	/// The public key in the encoding its algorithm defines.
	public let rawRepresentation: Data

	/// Creates a key from its encoding,
	/// Returns `nil` if `scheme` is not in the suite's
	/// set or `rawRepresentation` does not have the length `scheme` fixes.
	public init?(suite: ProtocolSuite, scheme: SignatureScheme, rawRepresentation: Data) {
		guard suite.signatureSchemes.contains(scheme),
			rawRepresentation.count == scheme.publicKeyByteCount
		else { return nil }
		self.suite = suite
		self.scheme = scheme
		// A slice keeps its indices, so copy to start at 0.
		self.rawRepresentation = Data(rawRepresentation)
	}

	/// Returns whether `signature` is this key's signature, under `label`, over `inputs`.
	func isValidSignature(
		_ signature: Data, under label: Label, over inputs: [HashInput]
	) -> Bool {
		let hash = suite.hash(under: label, over: inputs)
		return switch scheme {
		case .ed25519:
			(try? Curve25519.Signing.PublicKey(rawRepresentation: rawRepresentation))?
				.isStrictlyValidSignature(signature, for: suite0SignPrefix + hash)
				?? false
		case .mldsa65:
			(try? MLDSA65.PublicKey(rawRepresentation: rawRepresentation))?
				.isValidSignature(signature, for: hash, context: mldsaContext)
				?? false
		}
	}
}

/// An identity key that can sign.
public struct IdentitySigningKey: Sendable {
	private enum PrivateKey {
		case ed25519(Curve25519.Signing.PrivateKey)
		case mldsa65(MLDSA65.PrivateKey)
	}

	/// The public half of this key.
	public let verifyingKey: IdentityVerifyingKey
	private let privateKey: PrivateKey

	/// Creates the key that `seed` determines, or returns `nil` if `scheme` is not in the
	/// suite's set or `seed` is not 32 bytes.
	///
	/// - Parameter seed: The RFC 8032 private key for Ed25519, or the seed ξ of FIPS 204 for
	///   ML-DSA. For a new key, use 32 bytes from a cryptographically secure random source.
	public init?(suite: ProtocolSuite, scheme: SignatureScheme, seed: some ContiguousBytes) {
		let privateKey: PrivateKey
		let publicKey: Data
		do {
			switch scheme {
			case .ed25519:
				let key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
				(privateKey, publicKey) = (
					.ed25519(key), key.publicKey.rawRepresentation
				)
			case .mldsa65:
				let key = try MLDSA65.PrivateKey(
					seedRepresentation: seed.withUnsafeBytes { Data($0) },
					publicKey: nil)
				(privateKey, publicKey) = (
					.mldsa65(key), key.publicKey.rawRepresentation
				)
			}
		} catch {
			return nil
		}
		guard
			let verifyingKey = IdentityVerifyingKey(
				suite: suite, scheme: scheme, rawRepresentation: publicKey)
		else { return nil }
		self.verifyingKey = verifyingKey
		self.privateKey = privateKey
	}

	/// Returns a signature under `label` over `inputs`: `Sign(sk, label; inputs)` of spec
	/// section 4.1.
	func signature(under label: Label, over inputs: [HashInput]) throws -> Data {
		let hash = verifyingKey.suite.hash(under: label, over: inputs)
		return switch privateKey {
		case .ed25519(let key): try key.signature(for: suite0SignPrefix + hash)
		case .mldsa65(let key): try key.signature(for: hash, context: mldsaContext)
		}
	}
}
