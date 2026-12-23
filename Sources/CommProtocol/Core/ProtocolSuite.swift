/// A protocol suite this library supports (spec section 4).
///
/// The raw value is the suite's number on the wire.
public enum ProtocolSuite: UInt16, Sendable {
	/// The predecessor protocol's classical key, read as the root of a migrated lineage.
	case suite0 = 0
	/// SHA-256 and ML-DSA-65.
	case suite1 = 1

	/// The algorithms an identity key of this suite can use.
	public var signatureSchemes: Set<SignatureScheme> {
		switch self {
		case .suite0: [.ed25519]
		case .suite1: [.mlDSA65]
		}
	}

	/// The kinds of claim a descriptor of this suite can make.
	public var claimTags: Set<ClaimTag> {
		switch self {
		case .suite0, .suite1: [.atproto]
		}
	}
}

/// An identity-key algorithm, by its code in the TLS SignatureScheme registry.
public enum SignatureScheme: UInt16, Sendable {
	/// Pure Ed25519, which only suite 0 uses.
	case ed25519 = 0x0807
	/// Pure ML-DSA-65. draft-ietf-tls-mldsa-01 requests this code, which is provisional
	/// until registered.
	case mlDSA65 = 0x0905

	/// The length that the algorithm fixes for a public key.
	public var publicKeyByteCount: Int {
		switch self {
		case .ed25519: 32
		case .mlDSA65: 1952
		}
	}
}

/// What kind of identity a descriptor claims (spec section 13.2).
public enum ClaimTag: UInt16, Sendable {
	/// The claim's subject is an atproto DID.
	case atproto = 1
}
