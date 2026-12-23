import Foundation

/// A sealed object stored outside the frame, with what it takes to fetch, check and open it.
///
/// Only the key's length is checked here. The others are fixed by the sealing scheme, and a wrong
/// one never matches the object.
struct Attachment: Hashable, Sendable {
	/// The sealed container's salt, commitment and keyed snapshot, against which each segment is
	/// checked.
	let sealHeader: Data
	/// The digest of the sealed object, which is also its name in storage.
	let ciphertextDigest: Data
	/// The digest of the object itself.
	let plaintextDigest: Data
	/// The object's length, which caps how much to fetch.
	let plaintextLength: UInt64
	/// The key the object is sealed under.
	let contentKey: Data

	/// Creates an attachment, or returns `nil` unless `contentKey` is 32 bytes.
	init?(
		sealHeader: Data, ciphertextDigest: Data, plaintextDigest: Data,
		plaintextLength: UInt64, contentKey: Data
	) {
		fatalError("not implemented")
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

	init(from decoder: any Decoder) throws {
		fatalError("not implemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("not implemented")
	}
}

/// What a voice message says about its audio.
struct AudioParams: Hashable, Sendable {
	/// The digest of the audio up to the end of one segment.
	struct Checkpoint: Hashable, Sendable {
		let segment: UInt64
		let prefixDigest: Data
	}

	/// How long the audio plays, as a hint.
	let durationMs: UInt64
	/// Lets a player check the start of the audio before it has the rest.
	let checkpoints: [Checkpoint]

	init(durationMs: UInt64, checkpoints: [Checkpoint] = []) {
		self.durationMs = durationMs
		self.checkpoints = checkpoints
	}
}

extension AudioParams: Codable {
	enum CodingKeys: Int, CodingKey {
		case durationMs = 1
		case checkpoints = 2
	}

	init(from decoder: any Decoder) throws {
		fatalError("not implemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("not implemented")
	}
}

/// Encodes as `[segment, prefixDigest]`.
extension AudioParams.Checkpoint: Codable {
	init(from decoder: any Decoder) throws {
		fatalError("not implemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("not implemented")
	}
}
