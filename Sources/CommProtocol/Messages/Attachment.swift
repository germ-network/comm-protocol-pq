import Foundation

/// A sealed object stored outside the frame, with what it takes to fetch, check and open it.
///
/// Only the key's length is checked here. The others are fixed by the sealing scheme, and a wrong
/// one never matches the object.
public struct Attachment: Hashable, Sendable {
	/// The sealed container's salt, commitment and keyed snapshot, against which each segment is
	/// checked.
	public let sealHeader: Data
	/// The digest of the sealed object, which is also its name in storage.
	public let ciphertextDigest: Data
	/// The digest of the object itself.
	public let plaintextDigest: Data
	/// The object's length, which caps how much to fetch.
	public let plaintextLength: UInt64
	/// The key the object is sealed under.
	public let contentKey: Data

	/// Creates an attachment, or returns `nil` unless `contentKey` is 32 bytes.
	public init?(
		sealHeader: Data, ciphertextDigest: Data, plaintextDigest: Data,
		plaintextLength: UInt64, contentKey: Data
	) {
		guard contentKey.count == 32 else { return nil }
		self.sealHeader = Data(sealHeader)
		self.ciphertextDigest = Data(ciphertextDigest)
		self.plaintextDigest = Data(plaintextDigest)
		self.plaintextLength = plaintextLength
		self.contentKey = Data(contentKey)
	}
}

extension Attachment: Codable {
	enum CodingKeys: Int, CodingKey {
		case sealHeader = 1
		case ciphertextDigest = 2
		case plaintextDigest = 3
		case plaintextLength = 4
		case contentKey = 5
	}

	public init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		func bytes(_ key: CodingKeys) throws -> Data {
			try container.superDecoder(forKey: key).byteString()
		}
		guard
			let attachment = Self(
				sealHeader: try bytes(.sealHeader),
				ciphertextDigest: try bytes(.ciphertextDigest),
				plaintextDigest: try bytes(.plaintextDigest),
				plaintextLength: try container.decode(
					UInt64.self, forKey: .plaintextLength),
				contentKey: try bytes(.contentKey))
		else {
			throw DecodingError.dataCorruptedError(
				forKey: .contentKey, in: container,
				debugDescription: "An attachment's key is 32 bytes.")
		}
		self = attachment
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(sealHeader, forKey: .sealHeader)
		try container.encode(ciphertextDigest, forKey: .ciphertextDigest)
		try container.encode(plaintextDigest, forKey: .plaintextDigest)
		try container.encode(plaintextLength, forKey: .plaintextLength)
		try container.encode(contentKey, forKey: .contentKey)
	}
}

/// What a voice message says about its audio.
public struct AudioParams: Hashable, Sendable {
	/// The digest of the audio up to the end of one segment.
	public struct Checkpoint: Hashable, Sendable {
		/// The number of the segment.
		public let segment: UInt64
		/// The digest of the audio through the end of that segment.
		public let prefixDigest: Data

		/// Creates a checkpoint at the end of `segment`.
		public init(segment: UInt64, prefixDigest: Data) {
			self.segment = segment
			self.prefixDigest = Data(prefixDigest)
		}
	}

	/// How long the audio plays, as a hint.
	public let durationMs: UInt64
	/// Lets a player check the start of the audio before it has the rest.
	public let checkpoints: [Checkpoint]

	/// Creates the parameters of audio that plays for `durationMs` milliseconds.
	public init(durationMs: UInt64, checkpoints: [Checkpoint] = []) {
		self.durationMs = durationMs
		self.checkpoints = checkpoints
	}
}

extension AudioParams: Codable {
	enum CodingKeys: Int, CodingKey {
		case durationMs = 1
		case checkpoints = 2
	}

	public init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		durationMs = try container.decode(UInt64.self, forKey: .durationMs)
		checkpoints =
			try container.decodeOptional([Checkpoint].self, forKey: .checkpoints) ?? []
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(durationMs, forKey: .durationMs)
		if !checkpoints.isEmpty {
			try container.encode(checkpoints, forKey: .checkpoints)
		}
	}
}

/// Encodes as `[segment, prefixDigest]`.
extension AudioParams.Checkpoint: Codable {
	public init(from decoder: any Decoder) throws {
		var container = try decoder.arrayContainer(count: 2)
		self.init(
			segment: try container.decode(UInt64.self),
			prefixDigest: try container.superDecoder().byteString())
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.unkeyedContainer()
		try container.encode(segment)
		try container.encode(prefixDigest)
	}
}
