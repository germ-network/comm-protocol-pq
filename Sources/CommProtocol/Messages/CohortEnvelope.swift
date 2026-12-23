import Foundation

/// A frame: what one MLS application message carries to a cohort.
///
/// Members are named by member index.
struct CohortEnvelope: Hashable, Sendable {
	/// The frame's number in its sender's stream.
	let seq: UInt64
	/// What the sender has received of other members' streams.
	let acks: [UInt64: Ack]
	/// The encoded Content, byte for byte as it was received. It may not parse, which does not
	/// make the frame invalid. A frame from a later version of the protocol may have none.
	let content: Data?
	/// The conversation the frame belongs to, or `nil` for the cohort's default thread.
	let thread: ThreadID?
	/// Grants for reaching the sender, each supply for one member alone.
	let grants: [UInt64: Supply]
	/// The sender's standing grant, while another member may not hold it.
	let standingGrant: MailboxKey?

	/// Creates a frame to send.
	///
	/// It always has content: "A sender MUST NOT send an envelope frame unless it carries
	/// user-initiated content."
	init(
		seq: UInt64, content: Data, thread: ThreadID? = nil, acks: [UInt64: Ack] = [:],
		grants: [UInt64: Supply] = [:], standingGrant: MailboxKey? = nil
	) {
		self.seq = seq
		self.acks = acks
		self.content = content
		self.thread = thread
		self.grants = grants
		self.standingGrant = standingGrant
	}
}

/// Read it with `StrictCBOR.decode`, which ignores unknown keys. A frame that fails to decode is
/// discarded whole.
extension CohortEnvelope: Codable {
	enum CodingKeys: Int, CodingKey {
		case seq = 1
		case acks = 2
		case content = 3
		case thread = 4
		case grants = 5
		case standingGrant = 6
	}

	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		seq = try container.decode(UInt64.self, forKey: .seq)
		acks =
			try container.decodeOptional(MemberMap<Ack>.self, forKey: .acks)?.values
			?? [:]
		content = try container.decodeOptional(ByteString.self, forKey: .content)?.bytes
		thread = try container.decodeOptional(ThreadID.self, forKey: .thread)
		grants =
			try container.decodeOptional(MemberMap<Supply>.self, forKey: .grants)?
			.values ?? [:]
		standingGrant = try container.decodeOptional(
			MailboxKey.self, forKey: .standingGrant)
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(seq, forKey: .seq)
		if !acks.isEmpty {
			try container.encode(MemberMap(acks), forKey: .acks)
		}
		try container.encodeIfPresent(content, forKey: .content)
		try container.encodeIfPresent(thread, forKey: .thread)
		if !grants.isEmpty {
			try container.encode(MemberMap(grants), forKey: .grants)
		}
		try container.encodeIfPresent(standingGrant, forKey: .standingGrant)
	}
}

/// What one member has received of another's stream.
struct Ack: Hashable, Sendable {
	/// The highest `seq` received.
	let high: UInt64
	/// The frames missing below `high`, or `nil` if none is.
	let bitmap: Data?

	/// Creates an acknowledgement, or returns `nil` if `bitmap` is not 1 to 128 bytes.
	init?(high: UInt64, bitmap: Data?) {
		if let bitmap, !(1...128).contains(bitmap.count) { return nil }
		self.high = high
		self.bitmap = bitmap.map { Data($0) }
	}
}

extension Ack: Codable {
	enum CodingKeys: Int, CodingKey {
		case high = 1
		case bitmap = 2
	}

	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		let high = try container.decode(UInt64.self, forKey: .high)
		let bitmap = try container.decodeOptional(ByteString.self, forKey: .bitmap)?.bytes
		guard let ack = Self(high: high, bitmap: bitmap) else {
			throw DecodingError.dataCorruptedError(
				forKey: .bitmap, in: container,
				debugDescription: "A bitmap is 1 to 128 bytes.")
		}
		self = ack
	}
}

/// Names a conversation among a cohort other than its default thread.
struct ThreadID: Hashable, Sendable {
	/// The id itself: 16 random bytes, chosen by the member that starts the thread.
	let bytes: Data

	/// Creates an id from `bytes`, or returns `nil` unless there are 16 of them.
	init?(_ bytes: Data) {
		guard bytes.count == 16 else { return nil }
		self.bytes = Data(bytes)
	}
}

/// Encodes as a byte string.
extension ThreadID: Codable {
	init(from decoder: any Decoder) throws {
		guard let id = Self(try decoder.byteString()) else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "A thread id is 16 bytes."))
		}
		self = id
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.singleValueContainer()
		try container.encode(bytes)
	}
}

/// The wire form of values by member index: `{ + uint => Value }`.
///
/// `[UInt64: Value]` would encode as an array, since only `Int` and `String` keys make a map.
struct MemberMap<Value: Codable>: Codable {
	let values: [UInt64: Value]

	init(_ values: [UInt64: Value]) {
		self.values = values
	}

	/// Throws if the map is empty or has a key that is negative or does not fit an `Int`, which
	/// swift-cbor cannot read.
	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: Index.self)
		guard !container.allKeys.isEmpty else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "A map by member index is not empty."))
		}
		var values: [UInt64: Value] = [:]
		for index in container.allKeys {
			guard let member = UInt64(exactly: index.value) else {
				throw DecodingError.dataCorruptedError(
					forKey: index, in: container,
					debugDescription: "A member index is not negative.")
			}
			values[member] = try container.decode(Value.self, forKey: index)
		}
		self.values = values
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: Index.self)
		for (member, value) in values {
			guard let index = Int(exactly: member) else {
				throw EncodingError.invalidValue(
					member,
					.init(
						codingPath: encoder.codingPath,
						debugDescription: "A member index fits an Int."))
			}
			try container.encode(value, forKey: Index(intValue: index))
		}
	}

	private struct Index: CodingKey {
		let value: Int

		init(intValue: Int) {
			value = intValue
		}

		init?(stringValue: String) {
			guard let value = Int(stringValue) else { return nil }
			self.value = value
		}

		var intValue: Int? { value }
		var stringValue: String { String(value) }
	}
}

private struct ByteString: Decodable {
	let bytes: Data

	init(from decoder: any Decoder) throws {
		bytes = try decoder.byteString()
	}
}

extension KeyedDecodingContainer {
	/// Returns `nil` only if `key` is absent, where `decodeIfPresent` also reads null and
	/// undefined as absent.
	fileprivate func decodeOptional<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T?
	{
		contains(key) ? try decode(type, forKey: key) : nil
	}
}
