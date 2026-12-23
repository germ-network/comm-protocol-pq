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
		fatalError("unimplemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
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
		fatalError("unimplemented")
	}
}

extension Ack: Codable {
	enum CodingKeys: Int, CodingKey {
		case high = 1
		case bitmap = 2
	}

	init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}
}

/// Names a conversation among a cohort other than its default thread.
struct ThreadID: Hashable, Sendable {
	/// The id itself: 16 random bytes, chosen by the member that starts the thread.
	let bytes: Data

	/// Creates an id from `bytes`, or returns `nil` unless there are 16 of them.
	init?(_ bytes: Data) {
		fatalError("unimplemented")
	}
}

/// Encodes as a byte string.
extension ThreadID: Codable {
	init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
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
		fatalError("unimplemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
