/// This member's own stream to a cohort, under one lineage.
///
/// The lineage and its numbering are one value because "A lineage continues only together with
/// its sequence state": a client that restores its identity key without this starts a new
/// lineage.
///
/// It follows each frame until its fate is settled for every other member: confirmed, or closed by
/// a discontinuous change. A member that never acknowledges keeps every frame sent to it here.
///
/// `Slot` names what a frame's content writes.
struct SentStream<Slot: Codable & Sendable>: Codable, Sendable {
	/// The frames whose state an acknowledgement changed for its sender, by `seq`.
	struct Outcome {
		/// The frames that member is now known to have received. One reported lost can still turn
		/// up here; nothing follows after that.
		var confirmed: [UInt64: Slot] = [:]
		/// The frames to show as not delivered. "A client MUST NOT re-send content automatically."
		var lost: [UInt64: Slot] = [:]
	}

	private struct Frame: Codable {
		let seq: UInt64
		let slot: Slot
		/// The members for which the frame is neither confirmed nor closed, by index.
		var recipients: [UInt64: Recipient]
	}

	private struct Recipient: Codable {
		/// The lineage of the member's seat in the session that carried the frame.
		let lineage: LineageID
		var isLost = false
	}

	/// The latest acknowledgement of one member's stream.
	private struct SentAck: Codable {
		let ack: Ack
		/// The first frame that carried it. Every later one does too, until that member confirms
		/// one of them.
		let firstSeq: UInt64
		var isConfirmed = false
	}

	/// The lineage this member sends under.
	let lineage: LineageID
	private let ownIndex: UInt64
	/// The number of the last frame sent, or 0 before the first.
	private(set) var lastSeq: UInt64 = 0
	/// In ascending order.
	private var unsettled: [Frame] = []
	private var sentAcks: [UInt64: SentAck] = [:]

	/// Creates the stream of a lineage that has sent the cohort nothing.
	///
	/// - Parameter ownIndex: This member's own index.
	init(ownIndex: UInt64, lineage: LineageID) {
		self.ownIndex = ownIndex
		self.lineage = lineage
	}

	/// Numbers the next frame, and records it as sent.
	///
	/// - Parameters:
	///   - slot: The slot its content writes.
	///   - seats: The lineage of each member's seat in the session that will carry it, by index.
	///   - received: What this member has received.
	/// - Returns: The frame's `seq` and `acks`. Send the entries as they are: when a
	///   member confirms the frame, the entry about its stream counts as confirmed too.
	mutating func takeNextFrame(
		writing slot: Slot, toSeats seats: [UInt64: LineageID],
		acknowledging received: StreamBook
	) -> (seq: UInt64, acks: [UInt64: Ack]) {
		lastSeq += 1
		let others = seats.filter { $0.key != ownIndex }
		var acks: [UInt64: Ack] = [:]
		for (member, seatLineage) in others {
			// An entry describes the stream of the lineage "that member holds in the session
			// carrying the frame".
			guard let view = received.view(of: member), view.lineage == seatLineage,
				let ack = Ack(view: view)
			else { continue }
			if sentAcks[member]?.ack != ack {
				sentAcks[member] = SentAck(ack: ack, firstSeq: lastSeq)
			}
			if sentAcks[member]?.isConfirmed == false {
				acks[member] = ack
			}
		}
		if !others.isEmpty {
			unsettled.append(
				Frame(
					seq: lastSeq, slot: slot,
					recipients: others.mapValues { Recipient(lineage: $0) }))
		}
		return (lastSeq, acks)
	}

	/// Applies the `acks` of a frame from `sender`.
	///
	/// Pass only those of a frame that `StreamBook.receive` took into the current view. After a
	/// discontinuous change within one lineage, an entry from an old session would otherwise
	/// settle frames sent to the new identity key.
	///
	/// Only the entry for this member is read. Pass each confirmed number to
	/// `GrantBook.recordConfirmation(ofFrame:by:)`.
	///
	/// - Parameter ownLineage: The lineage of this member's own seat in the session that carried the
	///   frame, whose stream the entry describes. If it is another than this stream's, nothing
	///   changes.
	mutating func apply(
		_ acks: [UInt64: Ack], from sender: SenderContext, ownLineage: LineageID
	) -> Outcome {
		var outcome = Outcome()
		guard ownLineage == lineage, let ack = acks[ownIndex] else { return outcome }
		let member = sender.member
		let start = firstUnsettledIndex(from: ack.window.lowerBound)
		let range = unsettled[start...].prefix { $0.seq <= ack.high }.indices
		var remaining: [Frame] = []
		for var frame in unsettled[range] {
			if let recipient = frame.recipients[member],
				recipient.lineage == sender.lineage
			{
				if !ack.marksMissing(frame.seq) {
					frame.recipients[member] = nil
					outcome.confirmed[frame.seq] = frame.slot
				} else if !recipient.isLost {
					frame.recipients[member]?.isLost = true
					outcome.lost[frame.seq] = frame.slot
				}
			}
			if !frame.recipients.isEmpty {
				remaining.append(frame)
			}
		}
		unsettled.replaceSubrange(range, with: remaining)
		if let sent = sentAcks[member],
			outcome.confirmed.keys.contains(where: { $0 >= sent.firstSeq })
		{
			sentAcks[member]?.isConfirmed = true
		}
		return outcome
	}

	/// Records that this member accepted a discontinuous change of `member`'s identity key: no
	/// frame sent before it changes state for that member any more.
	///
	/// Call it together with `StreamBook.restartStream`, before sending to the new identity key or
	/// applying anything it sent.
	mutating func closeFrames(to member: UInt64) {
		for index in unsettled.indices {
			unsettled[index].recipients[member] = nil
		}
		unsettled.removeAll { $0.recipients.isEmpty }
		sentAcks[member] = nil
	}

	/// The index in `unsettled` of the first frame numbered `seq` or above.
	///
	/// A binary search, since a member that never acknowledges keeps every frame there.
	private func firstUnsettledIndex(from seq: UInt64) -> Int {
		var range = unsettled.indices
		while !range.isEmpty {
			let middle = range.lowerBound + range.count / 2
			if unsettled[middle].seq < seq {
				range = (middle + 1)..<range.upperBound
			} else {
				range = range.lowerBound..<middle
			}
		}
		return range.lowerBound
	}
}
