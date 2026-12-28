import Foundation

/// Names a write to a message by its cohort, sender and content.
public struct MessageRef: Hashable, Sendable {
	/// The reference as it is carried: the number of the hash, which is 1, then the digest.
	let bytes: Data

	/// Creates a reference from its encoding, or returns `nil` unless `bytes` are the number 1
	/// and a 32-byte digest, "the only value for this content format".
	init?(_ bytes: Data) {
		guard bytes.count == 34, bytes.starts(with: [0, 1]) else { return nil }
		self.bytes = Data(bytes)
	}

	fileprivate init(digest: Data) {
		bytes = Data([0, 1]) + digest
	}
}

/// Encodes as a byte string.
extension MessageRef: Codable {
	public init(from decoder: any Decoder) throws {
		guard let reference = Self(try decoder.byteString()) else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "Not a reference to a content."))
		}
		self = reference
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.singleValueContainer()
		try container.encode(bytes)
	}
}

/// A content as one member of a cohort wrote it, with its place among that member's writes.
public struct Write: Codable, Hashable, Sendable {
	/// Who wrote it, as the session authenticates.
	public let author: DID
	/// What it wrote.
	public let content: Content
	/// What later writes, replies and reactions name it by.
	public let reference: MessageRef
	/// The thread its frame was labelled with, or `nil` for the cohort's default thread.
	public let thread: ThreadID?
	/// The place of the frame's view among the views of the author's streams.
	let viewOrdinal: UInt64
	/// The frame's number in that stream.
	let seq: UInt64

	/// Reads the content of a frame, or throws if a receiver ignores it.
	///
	/// The reference covers `encoded` byte for byte, unknown keys included.
	///
	/// - Parameters:
	///   - encoded: `CohortEnvelope.content`, as received or as sent.
	///   - author: The frame's sender, a member of `cohort`.
	///   - cohort: The cohort it was sent to.
	///   - viewOrdinal: `StreamBook.viewOrdinal(for:)` of the sender, asked after
	///     `StreamBook.receive`. If that is `nil`, ignore the content. For this member's own
	///     frames, the number of lineages it sent to the cohort under before the current one.
	///   - seq: The frame's number.
	///   - thread: The frame's thread.
	init(
		_ encoded: Data, by author: DID, in cohort: Cohort, viewOrdinal: UInt64,
		seq: UInt64, thread: ThreadID? = nil
	) throws {
		content = try StrictCBOR.decode(Content.self, from: encoded)
		self.author = author
		self.viewOrdinal = viewOrdinal
		self.seq = seq
		self.thread = thread
		// "The hash is fixed by the content format, not by the sender's identity-key suite".
		reference = MessageRef(
			digest: ProtocolSuite.suite1.hash(
				under: .contentReference,
				over: cohort.members.map { .bytes($0.utf8) }
					+ [
						.bytes(author.utf8), .bytes(content.salt),
						.bytes(encoded),
					]))
	}
}

extension Write: Comparable {
	/// Returns whether `rhs` is the later write, for two by one author.
	///
	/// "Writes to a slot are ordered by (lineage order, `seq`)". A change of lineage always starts
	/// a new view, so views are in lineage order. Two frames can carry one `seq`; then the greater
	/// reference is the later, so that every receiver settles on the same one.
	public static func < (lhs: Write, rhs: Write) -> Bool {
		if lhs.viewOrdinal != rhs.viewOrdinal { return lhs.viewOrdinal < rhs.viewOrdinal }
		if lhs.seq != rhs.seq { return lhs.seq < rhs.seq }
		return lhs.reference.bytes.lexicographicallyPrecedes(rhs.reference.bytes)
	}
}
