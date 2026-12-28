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
	/// is current for the reader in its suite, and the reader rejects "same lineage, equal or
	/// lower depth".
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
		taken.contains { $0.contains(seq) }
	}

	/// How many frames below `highest` were lost if no more arrive.
	///
	/// A reopened view counts from the lowest number it holds, since the view before it may have
	/// taken the earlier ones; an acknowledgement still marks those missing. The sender chooses
	/// its numbers, so the count can be any size.
	var holeCount: UInt64 {
		guard let first = taken.first else { return 0 }
		let gaps = zip(taken, taken.dropFirst()).map { $1.lowerBound - $0.upperBound - 1 }
		// Numbering starts at 1, though a wrong frame may be numbered 0.
		let start = reopenedAtDepth == nil ? min(1, first.lowerBound) : first.lowerBound
		return gaps.reduce(first.lowerBound - start, +)
	}

	/// Returns whether the view takes frames from `sender`.
	fileprivate func accepts(_ sender: SenderContext) -> Bool {
		sender.lineage == lineage && sender.formationDepth >= reopenedAtDepth ?? 0
	}

	fileprivate mutating func insert(_ seq: UInt64) {
		guard !contains(seq) else { return }
		// `seq` is strictly between the ranges at `next - 1` and `next`, so neither sum
		// overflows.
		let next = taken.firstIndex { $0.lowerBound > seq } ?? taken.endIndex
		let joinsPrevious = next > 0 && taken[next - 1].upperBound + 1 == seq
		let joinsNext = next < taken.endIndex && seq + 1 == taken[next].lowerBound
		let merged = (joinsPrevious ? next - 1 : next)..<(joinsNext ? next + 1 : next)
		let lower = joinsPrevious ? taken[next - 1].lowerBound : seq
		let upper = joinsNext ? taken[next].upperBound : seq
		taken.replaceSubrange(merged, with: [lower...upper])
	}

	/// Forgets the numbers taken. The rest still tells which frames belong to the view.
	fileprivate mutating func close() {
		taken = []
	}
}

/// The views of each other member's stream in one cohort: the current one, and what ranks the
/// closed ones.
struct StreamBook: Codable, Sendable {
	/// What taking a frame into a view tells about it.
	struct Receipt: Hashable {
		/// The place of the view that took it among the member's successive views.
		let viewOrdinal: UInt64
		/// Whether its number is higher than any the view held.
		let isHighest: Bool
	}

	/// Each member's successive views. The last one is current, and the others are closed.
	private var views: [UInt64: [StreamView]] = [:]

	/// Creates a book that has received nothing.
	init() {}

	/// Returns the current view of `member`'s stream, or `nil` if there is none yet.
	func view(of member: UInt64) -> StreamView? {
		views[member]?.last
	}

	/// Returns the ordinal of the view that `sender`'s frames belong to, or `nil` if this member
	/// never accepted `sender`'s lineage. Call it after `receive`, which opens the first view.
	///
	/// For a frame that `receive` took, that is the current view. For one it refused, it is the
	/// closed view that would have taken it, so a frame ranks the same whether it came before or
	/// after the change that closed its view. This rests on a replaced lineage never coming back,
	/// and on `restartStream` having recorded every change.
	func viewOrdinal(for sender: SenderContext) -> UInt64? {
		views[sender.member]?.last { $0.accepts(sender) }?.ordinal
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
		var successive = successiveViews(of: sender.member, startingIn: sender.lineage)
		var view = successive.removeLast()
		guard view.accepts(sender) else { return nil }
		let isHighest = view.highest.map { seq > $0 } ?? true
		view.insert(seq)
		views[sender.member] = successive + [view]
		return Receipt(viewOrdinal: view.ordinal, isHighest: isHighest)
	}

	/// Records that this member accepted a discontinuous change of `member`'s identity key: closes
	/// the current view and opens an empty one.
	///
	/// Call this, `GrantBook.restartStream(of:)` and `SentStream.closeFrames(to:)` once for each
	/// accepted change, in the order accepted and in every cohort with that DID, before sending to
	/// the new identity key or reading anything it sent. Call them even if no frame ever came, so
	/// that the old stream's late frames keep their place.
	///
	/// - Parameters:
	///   - oldLineage: The lineage of the descriptor that was replaced, whether or not a frame of
	///     it was ever taken.
	///   - newLineage: The lineage of the new descriptor. If it is the same, the sender may go on
	///     with its numbering, and the new view starts wherever it is.
	///   - depth: The new descriptor's depth. Within the same lineage it must be greater than that
	///     of any descriptor accepted before: a reader rejects "same lineage, equal or lower depth".
	/// - Returns: The number of holes in the closed view, whose frames now count as lost.
	mutating func restartStream(
		of member: UInt64, from oldLineage: LineageID, to newLineage: LineageID,
		atDepth depth: UInt64
	) -> UInt64 {
		var successive = successiveViews(of: member, startingIn: oldLineage)
		var closed = successive.removeLast()
		let holeCount = closed.holeCount
		closed.close()
		let opened = StreamView(
			lineage: newLineage, ordinal: closed.ordinal + 1,
			reopenedAtDepth: newLineage == oldLineage ? depth : nil)
		views[member] = successive + [closed, opened]
		return holeCount
	}

	/// Returns the views of `member`, or if there is none yet, an empty one of `lineage`.
	private func successiveViews(
		of member: UInt64, startingIn lineage: LineageID
	) -> [StreamView] {
		views[member] ?? [StreamView(lineage: lineage, ordinal: 0, reopenedAtDepth: nil)]
	}
}
