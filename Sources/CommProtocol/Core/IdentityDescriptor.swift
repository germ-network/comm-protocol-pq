import Foundation

/// The identity a descriptor's key stands for.
public enum Claim: Hashable, Sendable {
	/// The atproto account with this DID.
	case atproto(DID)

	/// Returns `nil` if the tag is not a known one, or the subject is not of its kind.
	init?(_ encoded: TaggedBytes) {
		switch ClaimTag(rawValue: encoded.tag) {
		case .atproto:
			guard let did = DID(utf8: encoded.bytes) else { return nil }
			self = .atproto(did)
		case nil: return nil
		}
	}

	var tag: ClaimTag {
		switch self {
		case .atproto: .atproto
		}
	}

	var subject: Data {
		switch self {
		case .atproto: did.utf8
		}
	}

	/// The DID whose repository publishes the key.
	var did: DID {
		switch self {
		case .atproto(let did): did
		}
	}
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
		guard key.suite.claimTags.contains(claim.tag),
			(lineage == nil) == (depth == 0),
			key.suite != .suite0 || (lineage == nil && authority == nil)
		else { return nil }
		self.key = key
		self.claim = claim
		self.lineage = lineage
		self.depth = depth
		self.authority = authority
	}

	/// The reference that names this descriptor, hashed from its fields on each access.
	public var reference: IdentityDescriptorRef {
		let digest = key.suite.hash(
			under: .identityDescriptor,
			over: [
				.uint16(key.suite.rawValue),
				.uint16(claim.tag.rawValue), .bytes(claim.subject),
				.uint16(key.scheme.rawValue), .bytes(key.rawRepresentation),
				lineage.map { .bytes($0.genesis.bytes) } ?? .absent,
				.uint64(depth),
				authority.map { .bytes($0.utf8) } ?? .absent,
			])
		return IdentityDescriptorRef(suite: key.suite, digest: digest)
	}

	/// The lineage this descriptor belongs to. For a genesis, this computes `reference`.
	public var lineageID: LineageID {
		lineage ?? LineageID(genesis: reference)
	}
}

extension IdentityDescriptor {
	/// Creates the suite-0 descriptor of the classical key in a DID's declaration, by spec
	/// section 7.1, or returns `nil` if the declaration contains no valid key.
	///
	/// - Parameters:
	///   - declaredKey: The bytes of `currentKey` in the latest `com.germnetwork.declaration`
	///     record of `did`: "Only the key in the latest revision" counts.
	///   - did: The DID whose repository holds the record.
	public init?(declaredKey: Data, by did: DID) {
		// The type byte of Ed25519 "in the predecessor's typed-key encoding".
		guard declaredKey.first == 0x03,
			let key = IdentityVerifyingKey(
				suite: .suite0, scheme: .ed25519,
				rawRepresentation: declaredKey.dropFirst())
		else { return nil }
		self.init(key: key, claim: .atproto(did), lineage: nil, depth: 0, authority: nil)
	}
}

/// Encodes as the map of spec section 5.1, for the application to store in a coder of its choice.
///
/// The library reads the wire form with `StrictCBOR.decodeCanonical`, which rejects every other
/// encoding of the same descriptor.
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
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		let suite = try container.decode(UInt64.self, forKey: .suite)
		let typedKey = try container.decode(TaggedBytes.self, forKey: .key)
		guard
			let suite = UInt16(exactly: suite).flatMap(ProtocolSuite.init),
			let scheme = SignatureScheme(rawValue: typedKey.tag),
			let key = IdentityVerifyingKey(
				suite: suite, scheme: scheme, rawRepresentation: typedKey.bytes),
			let claim = Claim(try container.decode(TaggedBytes.self, forKey: .claim)),
			let descriptor = Self(
				key: key, claim: claim,
				lineage: try container.decodeIfPresent(
					LineageID.self, forKey: .lineage),
				depth: try container.decode(UInt64.self, forKey: .depth),
				authority: try container.decodeIfPresent(
					DID.self, forKey: .authority))
		else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "Not a well-formed descriptor."))
		}
		self = descriptor
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(key.suite.rawValue, forKey: .suite)
		try container.encode(
			TaggedBytes(tag: key.scheme.rawValue, bytes: key.rawRepresentation),
			forKey: .key)
		try container.encode(
			TaggedBytes(tag: claim.tag.rawValue, bytes: claim.subject), forKey: .claim)
		// Not `encodeIfPresent`: an absent value is null, not a missing key.
		try container.encode(lineage, forKey: .lineage)
		try container.encode(depth, forKey: .depth)
		try container.encode(authority, forKey: .authority)
	}
}
