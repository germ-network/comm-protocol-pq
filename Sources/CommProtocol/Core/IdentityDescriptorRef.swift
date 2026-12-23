import Foundation

/// The compact reference to an identity descriptor: its suite and a hash of its fields.
///
/// Key what belongs to one identity key by this, and long-lived data by `LineageID`.
public struct IdentityDescriptorRef: Hashable, Sendable {
	/// The descriptor's suite.
	public let suite: ProtocolSuite
	/// The hash of the descriptor's fields, by the suite's hash function.
	let digest: Data
}

extension IdentityDescriptorRef {
	/// Creates a reference from its encoding, or returns `nil` unless `bytes` are a supported
	/// suite's number and a digest of the length that suite's hash has.
	public init?(_ bytes: Data) {
		let number = bytes.prefix(2).reduce(0) { $0 << 8 | UInt16($1) }
		guard bytes.count == 34, let suite = ProtocolSuite(rawValue: number) else {
			return nil
		}
		self.init(suite: suite, digest: Data(bytes.dropFirst(2)))
	}

	/// The reference as it is carried, hashed and signed: the suite's number, then the digest.
	public var bytes: Data {
		withUnsafeBytes(of: suite.rawValue.bigEndian) { Data($0) } + digest
	}

	/// Returns the descriptor that `candidate` encodes, or `nil` if it is not well formed or
	/// is not the one this reference names.
	///
	/// After `nil`, discard the candidate: the reference stays unresolved, not invalid.
	func descriptor(from candidate: Data) -> IdentityDescriptor? {
		guard
			let descriptor = try? StrictCBOR.decodeCanonical(
				IdentityDescriptor.self, from: candidate),
			descriptor.reference == self
		else { return nil }
		return descriptor
	}
}

/// Encodes as a byte string.
extension IdentityDescriptorRef: Codable {
	public init(from decoder: any Decoder) throws {
		guard let reference = Self(try decoder.byteString()) else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "Not a reference of a supported suite."))
		}
		self = reference
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.singleValueContainer()
		try container.encode(bytes)
	}
}

/// What stays the same while successions replace an identity's key: the reference to the first
/// descriptor of the lineage.
public struct LineageID: Hashable, Sendable {
	/// The reference to the lineage's genesis.
	public let genesis: IdentityDescriptorRef

	/// Creates the id of the lineage that starts with the descriptor `genesis` names.
	public init(genesis: IdentityDescriptorRef) {
		self.genesis = genesis
	}
}

/// Encodes as the reference alone.
extension LineageID: Codable {
	public init(from decoder: any Decoder) throws {
		genesis = try IdentityDescriptorRef(from: decoder)
	}

	public func encode(to encoder: any Encoder) throws {
		try genesis.encode(to: encoder)
	}
}
