import Foundation

/// What an MLS leaf is for, so that a credential made for one session is not valid in another.
enum CredentialContext: Hashable, Sendable {
	/// A 1:1 session, by its MLS group id.
	case oneToOne(groupID: Data)
	/// A bundle of sending groups.
	case bundle(id: Data)
	/// A published KeyPackage, before any session.
	case prejoin
}

extension ProtocolSuite {
	/// The MLS CredentialType that carries this suite's leaf credentials, or `nil` for suite 0,
	/// "since its descriptors never appear on a leaf" (spec section 8.4).
	var credentialType: UInt16? {
		fatalError("unimplemented")
	}
}

/// An identity key's statement that a leaf signature key acts for it in one context.
struct LeafCredential: Hashable, Sendable {
	/// The descriptor of the identity key that signed.
	let descriptor: IdentityDescriptorRef
	/// What the leaf key is for.
	let context: CredentialContext
	/// The leaf key's algorithm, as a TLS SignatureScheme code. The session's ciphersuite sets
	/// it, so it can be one that no identity key uses.
	let leafKeyScheme: UInt16
	/// The identity key's signature.
	let signature: Data

	/// Creates a credential for `leafKey`, signed by `identityKey`, or returns `nil` if `identityKey` is not the key of
	/// `descriptor` or its suite has no credential type.
	///
	/// Keep the credential for as long as the leaf key is used. "There is exactly one signed
	/// credential per (identity key, context, leaf key)", and signing again gives another.
	init?(
		leafKey: Data, leafKeyScheme: UInt16, context: CredentialContext,
		descriptor: IdentityDescriptor, identityKey: IdentitySigningKey
	) throws {
		fatalError("unimplemented")
	}

	/// Returns whether this credential names `descriptor` and that descriptor's key signed it
	/// for `leafKey`.
	func isSigned(by descriptor: IdentityDescriptor, for leafKey: Data) -> Bool {
		fatalError("unimplemented")
	}

	/// What the identity key signs under `Label.leafCredential`.
	static func signatureInputs(
		descriptor: IdentityDescriptorRef, context: CredentialContext,
		leafKeyScheme: UInt16,
		leafKey: Data
	) -> [HashInput] {
		fatalError("unimplemented")
	}
}

/// Encodes as the map of spec section 8.4. Read that encoding with `StrictCBOR.decodeCanonical`,
/// which rejects every other encoding of the same credential.
extension LeafCredential: Codable {
	enum CodingKeys: Int, CodingKey {
		case descriptor = 1
		case context = 2
		case leafKeyScheme = 3
		case signature = 4
	}

	/// Throws if the descriptor's suite has no credential type.
	init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
