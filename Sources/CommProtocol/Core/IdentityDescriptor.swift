import Foundation

/// The identity a descriptor's key stands for.
public enum Claim: Hashable, Sendable {
	/// The atproto account with this DID.
	case atproto(DID)
}

/// An immutable, well-formed binding of an identity key to the identity it stands for.
///
/// Every value meets the conditions of spec section 5.1, however it was made. That says nothing
/// of who made it: only the key directory tells whether the claimed identity uses the key.
public struct IdentityDescriptor: Hashable, Sendable {
	/// The identity key, with the suite of this descriptor.
	public let key: IdentityVerifyingKey
	/// The identity the key stands for.
	public let claim: Claim
	/// The lineage, or `nil` for a genesis, which cannot name itself.
	let lineage: LineageID?
	/// The position in the lineage: 0 for the genesis, one more for each succession.
	public let depth: UInt64
	/// The key change authority, whose repository endorses successions from this descriptor.
	public let authority: DID?

	/// Creates a descriptor, or returns `nil` if it would not be well formed.
	///
	/// - Parameters:
	///   - key: The identity key. One of suite 0 has no lineage and no authority, and may only
	///     come from the predecessor's directory.
	///   - lineage: The `lineageID` of the descriptor this one succeeds, or `nil` for a genesis.
	///   - depth: 0 for a genesis, and otherwise at least 1.
	public init?(
		key: IdentityVerifyingKey, claim: Claim, lineage: LineageID?, depth: UInt64,
		authority: DID?
	) {
		fatalError("unimplemented")
	}

	/// The reference that names this descriptor, hashed from its fields on each access.
	public var reference: IdentityDescriptorRef {
		fatalError("unimplemented")
	}

	/// The lineage this descriptor belongs to. For a genesis, this computes `reference`.
	public var lineageID: LineageID {
		lineage ?? LineageID(genesis: reference)
	}
}

/// Encodes as the map of spec section 5.1. Read that encoding with `StrictCBOR.decodeCanonical`,
/// which rejects every other encoding of the same descriptor.
extension IdentityDescriptor: Codable {
	enum CodingKeys: Int, CodingKey {
		case suite = 1
		case key = 2
		case claim = 3
		case lineage = 4
		case depth = 5
		case authority = 6
	}

	public init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}

	public func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
