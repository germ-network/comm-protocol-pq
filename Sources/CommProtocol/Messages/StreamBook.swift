/// This member's own stream to a cohort, under one lineage.
///
/// The lineage and its numbering are one value because "A lineage continues only together with
/// its sequence state": a client that restores its identity key without this starts a new
/// lineage.
struct SentStream: Codable, Sendable {
	/// The lineage this member sends under.
	let lineage: LineageID
	/// The number of the last frame sent, or 0 before the first.
	private(set) var lastSeq: UInt64 = 0

	/// Creates the stream of a lineage that has sent the cohort nothing.
	init(lineage: LineageID) {
		self.lineage = lineage
	}

	/// Returns the number for the next frame, and records it as sent.
	mutating func takeNextSeq() -> UInt64 {
		fatalError("unimplemented")
	}
}

/// Who sent a frame, as the session that carried it authenticates.
struct SenderContext: Hashable, Sendable {
	/// The sender's member index.
	let member: UInt64
	/// The lineage of the sender's seat, which it keeps for the life of the session.
	let lineage: LineageID
	/// The depth of the descriptor the sender's seat had when the session was formed. A seat can
	/// move to a later descriptor; this does not follow it.
	///
	/// Within a lineage it orders descriptors: a session is only formed with the descriptor that
	/// is current for the reader, which rejects "same lineage, equal or lower depth".
	let formationDepth: UInt64
}

/// A receiver's record of the frames it has taken from another member's stream.
struct StreamView: Codable, Sendable {
	/// The stream's lineage.
	let lineage: LineageID
	/// The view's place among this member's successive views: a later one is greater.
	let ordinal: UInt64
	/// In a view reopened in the middle of a stream, the depth of the descriptor it was reopened
	/// for: "never from an old session whose seat moved to it".
	private let reopenedAtDepth: UInt64?
	/// The numbers taken, as ascending ranges that do not touch.
	private var taken: [ClosedRange<UInt64>] = []

	fileprivate init(lineage: LineageID, ordinal: UInt64, reopenedAtDepth: UInt64?) {
		self.lineage = lineage
		self.ordinal = ordinal
		self.reopenedAtDepth = reopenedAtDepth
	}

	/// The highest number taken, or `nil` before the first.
	var highest: UInt64? {
		taken.last?.upperBound
	}

	/// Returns whether a frame numbered `seq` was taken.
	func contains(_ seq: UInt64) -> Bool {
		fatalError("unimplemented")
	}

	/// How many frames below `highest` were lost if no more arrive.
	///
	/// A reopened view counts from the lowest number it holds, since the view before it may have
	/// taken the earlier ones; an acknowledgement still marks those missing. The sender chooses its numbers, so the count can be any size.
	var holeCount: UInt64 {
		fatalError("unimplemented")
	}

	/// Returns whether the view takes frames from `sender`.
	fileprivate func accepts(_ sender: SenderContext) -> Bool {
		fatalError("unimplemented")
	}

	fileprivate mutating func insert(_ seq: UInt64) {
		fatalError("unimplemented")
	}
}

/// The current view of each other member's stream in one cohort.
struct StreamBook: Codable, Sendable {
	/// What taking a frame into a view tells about it.
	struct Receipt: Hashable {
		/// The place of the view that took it among the member's successive views.
		let viewOrdinal: UInt64
		/// Whether its number is higher than any the view held.
		let isHighest: Bool
	}

	private var views: [UInt64: StreamView] = [:]

	/// Creates a book that has received nothing.
	init() {}

	/// Returns the current view of `member`'s stream, or `nil` if there is none yet.
	func view(of member: UInt64) -> StreamView? {
		views[member]
	}

	/// Records the frame numbered `seq` in the current view of its sender's stream.
	///
	/// A frame whose number was already taken is taken too: "a frame with a wrong `seq` must not
	/// displace the real one."
	///
	/// Pass in frames only from a sender whose current descriptor is resolved and, if it changed
	/// discontinuously, accepted; hold the others.
	///
	/// - Returns: `nil`, with nothing recorded, if the frame is outside the current view: its
	///   session was formed with an identity key that a discontinuous change replaced. "Whether to
	///   show a frame that arrives on such a session is the application's to decide"; use nothing
	///   else in it.
	mutating func receive(_ seq: UInt64, from sender: SenderContext) -> Receipt? {
		fatalError("unimplemented")
	}

	/// Records that this member accepted a discontinuous change of `member`'s identity key: closes
	/// the current view and opens an empty one.
	///
	/// Call this and `GrantBook.restartStream(of:)` once for each accepted change, before reading
	/// anything the new identity key sent.
	///
	/// - Parameters:
	///   - oldLineage: The lineage of the descriptor that was replaced, whether or not a frame of
	///     it was ever taken.
	///   - newLineage: The lineage of the new descriptor. If it is the same, the sender may go on
	///     with its numbering, and the new view starts wherever it is.
	///   - depth: The new descriptor's depth.
	/// - Returns: The number of holes in the closed view, whose frames now count as lost.
	mutating func restartStream(
		of member: UInt64, from oldLineage: LineageID, to newLineage: LineageID,
		atDepth depth: UInt64
	) -> UInt64 {
		fatalError("unimplemented")
	}
}
