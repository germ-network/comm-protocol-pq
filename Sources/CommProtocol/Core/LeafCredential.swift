import Foundation

/// What an MLS leaf is for, so that a credential made for one session is not valid in another.
enum CredentialContext: Hashable, Sendable {
	/// A 1:1 session, by its MLS group id.
	case oneToOne(groupID: Data)
	/// A bundle of sending groups.
	case bundle(id: Data)
	/// A published KeyPackage, before any session.
	case prejoin

	/// Returns `nil` for an unknown tag, or for a prejoin value that is not empty, which "is
	/// invalid until a topic is defined" (spec section 8.4).
	init?(_ encoded: TaggedBytes) {
		switch encoded.tag {
		case 1: self = .oneToOne(groupID: encoded.bytes)
		case 2: self = .bundle(id: encoded.bytes)
		case 3 where encoded.bytes.isEmpty: self = .prejoin
		default: return nil
		}
	}

	/// The context's tag and value, as they are carried and signed.
	var encoded: TaggedBytes {
		switch self {
		case .oneToOne(let groupID): TaggedBytes(tag: 1, bytes: groupID)
		case .bundle(let id): TaggedBytes(tag: 2, bytes: id)
		case .prejoin: TaggedBytes(tag: 3, bytes: Data())
		}
	}
}

extension ProtocolSuite {
	/// The MLS CredentialType that carries this suite's leaf credentials, or `nil` for suite 0,
	/// "since its descriptors never appear on a leaf" (spec section 8.4).
	var credentialType: UInt16? {
		switch self {
		case .suite0: nil
		case .suite1: 0xF000 + rawValue
		}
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

	/// Creates a credential for `leafKey`, signed by `identityKey`, or returns `nil` if
	/// `identityKey` is not the key of `descriptor` or its suite has no credential type.
	///
	/// Keep the credential for as long as the leaf key is used. "There is exactly one signed
	/// credential per (identity key, context, leaf key)", and signing again gives another.
	init?(
		leafKey: Data, leafKeyScheme: UInt16, context: CredentialContext,
		descriptor: IdentityDescriptor, identityKey: IdentitySigningKey
	) throws {
		guard identityKey.verifyingKey == descriptor.key,
			descriptor.key.suite.credentialType != nil
		else { return nil }
		self.descriptor = descriptor.reference
		self.context = context
		self.leafKeyScheme = leafKeyScheme
		signature = try identityKey.signature(
			under: .leafCredential,
			over: Self.signatureInputs(
				descriptor: self.descriptor, context: context,
				leafKeyScheme: leafKeyScheme, leafKey: leafKey))
	}

	/// Returns whether this credential names `descriptor` and that descriptor's key signed it
	/// for `leafKey`.
	///
	/// The caller compares `context` with the session's, `leafKeyScheme` with the leaf's, and the
	/// credential type of the descriptor's suite with the leaf's.
	func isSigned(by descriptor: IdentityDescriptor, for leafKey: Data) -> Bool {
		descriptor.reference == self.descriptor
			&& descriptor.key.isValidSignature(
				signature, under: .leafCredential,
				over: Self.signatureInputs(
					descriptor: self.descriptor, context: context,
					leafKeyScheme: leafKeyScheme, leafKey: leafKey))
	}

	/// What the identity key signs under `Label.leafCredential`.
	static func signatureInputs(
		descriptor: IdentityDescriptorRef, context: CredentialContext,
		leafKeyScheme: UInt16,
		leafKey: Data
	) -> [HashInput] {
		let context = context.encoded
		return [
			.bytes(descriptor.bytes),
			.uint16(context.tag), .bytes(context.bytes),
			.uint16(leafKeyScheme), .bytes(leafKey),
		]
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

	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		let descriptor = try container.decode(
			IdentityDescriptorRef.self, forKey: .descriptor)
		let scheme = try container.decode(UInt64.self, forKey: .leafKeyScheme)
		guard descriptor.suite.credentialType != nil,
			let context = CredentialContext(
				try container.decode(TaggedBytes.self, forKey: .context)),
			let leafKeyScheme = UInt16(exactly: scheme)
		else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "Not a valid leaf credential."))
		}
		self.descriptor = descriptor
		self.context = context
		self.leafKeyScheme = leafKeyScheme
		signature = try container.superDecoder(forKey: .signature).byteString()
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(descriptor, forKey: .descriptor)
		try container.encode(context.encoded, forKey: .context)
		try container.encode(leafKeyScheme, forKey: .leafKeyScheme)
		try container.encode(signature, forKey: .signature)
	}
}
