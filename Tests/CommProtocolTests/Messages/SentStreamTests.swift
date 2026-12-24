import Foundation
import Testing

@testable import CommProtocol

/// This member is at index 0, and the others at 1 and 2, each in the lineage of its number.
struct SentStreamTests {
	private let first = SenderContext(number: 1)
	private let second = SenderContext(number: 2)

	/// The seats of a session, with the first of the others in `lineage`.
	private func seats(first lineage: LineageID = lineage(1)) -> [UInt64: LineageID] {
		[0: CommProtocolTests.lineage(0), 1: lineage, 2: CommProtocolTests.lineage(2)]
	}

	private func stream(sending count: Int = 0) -> SentStream<String> {
		var stream = SentStream<String>(ownIndex: 0, lineage: lineage(0))
		for _ in 0..<count {
			_ = send(on: &stream)
		}
		return stream
	}

	/// Sends a frame that writes the slot `slot(seq)`, and returns its `acks`.
	private func send(
		on stream: inout SentStream<String>, toSeats seats: [UInt64: LineageID]? = nil,
		acknowledging received: StreamBook = StreamBook()
	) -> [UInt64: Ack] {
		let seq = stream.lastSeq + 1
		let frame = stream.takeNextFrame(
			writing: slot(seq), toSeats: seats ?? self.seats(), acknowledging: received)
		#expect(frame.seq == seq)
		return frame.acks
	}

	private func slot(_ seq: UInt64) -> String {
		"slot \(seq)"
	}

	/// The entry of a member that took `high`, and everything in the window but `missing`.
	private func ack(_ high: UInt64, missing: some Sequence<UInt64> = []) -> Ack {
		var bitmap = Data()
		for seq in missing {
			let bit = Int(high - 1 - seq)
			while bitmap.count <= bit / 8 {
				bitmap.append(0)
			}
			bitmap[bit / 8] |= 0x80 >> UInt8(bit % 8)
		}
		return Ack(high: high, bitmap: bitmap.isEmpty ? nil : bitmap)!
	}

	/// Applies an entry for this member, and returns the numbers it confirmed and lost.
	private func apply(
		_ ack: Ack, from sender: SenderContext, to stream: inout SentStream<String>
	) -> Settled {
		settled(stream.apply([0: ack], from: sender, ownLineage: lineage(0)))
	}

	private func settled(_ outcome: SentStream<String>.Outcome) -> Settled {
		for (seq, written) in outcome.confirmed.merging(outcome.lost, uniquingKeysWith: +) {
			#expect(written == slot(seq))
		}
		return Settled(
			confirmed: outcome.confirmed.keys.sorted(), lost: outcome.lost.keys.sorted()
		)
	}

	private struct Settled: Equatable {
		var confirmed: [UInt64] = []
		var lost: [UInt64] = []
	}

	private func book(taking numbers: ClosedRange<UInt64>, from sender: SenderContext)
		-> StreamBook
	{
		var book = StreamBook()
		for number in numbers {
			#expect(book.receive(number, from: sender) != nil)
		}
		return book
	}

	private func stored<T: Codable>(_ value: T) throws -> T {
		try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
	}

	@Test("Frames are numbered from 1 without a gap, also after the stream was stored")
	func numbersFrames() throws {
		var stream = stream()
		#expect(stream.lastSeq == 0)
		for expected: UInt64 in 1...4 {
			let frame = stream.takeNextFrame(
				writing: "", toSeats: seats(), acknowledging: StreamBook())
			#expect(frame.seq == expected)
			#expect(stream.lastSeq == expected)
			stream = try stored(stream)
			#expect(stream.lineage == lineage(0))
		}
	}

	// MARK: Confirmation and loss

	@Test(
		"Every frame in the window is confirmed or, if marked missing, lost, and is told once"
	)
	func settlesFramesInTheWindow() {
		var stream = stream(sending: 6)
		let entry = ack(5, missing: [2, 4])
		#expect(
			apply(entry, from: first, to: &stream)
				== Settled(confirmed: [1, 3, 5], lost: [2, 4]))
		#expect(apply(entry, from: first, to: &stream) == Settled())
		#expect(
			apply(ack(6, missing: [2, 4]), from: first, to: &stream)
				== Settled(confirmed: [6]))
	}

	@Test("A frame below the window or above the highest number is neither confirmed nor lost")
	func leavesFramesOutsideTheWindow() {
		var stream = stream(sending: 1030)
		#expect(
			apply(ack(1028, missing: 4...1027), from: first, to: &stream)
				== Settled(confirmed: [1028], lost: Array(4...1027)))
		#expect(
			apply(ack(1027), from: second, to: &stream)
				== Settled(confirmed: Array(3...1027)))
		// They were left as they were, not settled unseen.
		#expect(
			apply(ack(3, missing: [2]), from: first, to: &stream)
				== Settled(confirmed: [1, 3], lost: [2]))
		#expect(apply(ack(3), from: second, to: &stream) == Settled(confirmed: [1, 2]))

		#expect(
			apply(
				ack(.max, missing: (.max - 1024)...(.max - 1)), from: first,
				to: &stream)
				== Settled())
		#expect(apply(ack(0), from: first, to: &stream) == Settled())
		#expect(
			apply(ack(1030, missing: [1029]), from: first, to: &stream)
				== Settled(confirmed: Array(6...1027) + [1030], lost: [1029]))
	}

	@Test("A confirmed frame stays confirmed when a later entry marks it missing")
	func keepsConfirmation() {
		var stream = stream(sending: 3)
		#expect(apply(ack(2), from: first, to: &stream) == Settled(confirmed: [1, 2]))
		#expect(
			apply(ack(3, missing: [1, 2]), from: first, to: &stream)
				== Settled(confirmed: [3]))
		#expect(apply(ack(3), from: first, to: &stream) == Settled())
	}

	@Test("A lost frame that arrives after all is confirmed")
	func confirmsLostFrames() {
		var stream = stream(sending: 3)
		#expect(
			apply(ack(3, missing: [1, 2]), from: first, to: &stream)
				== Settled(confirmed: [3], lost: [1, 2]))
		#expect(
			apply(ack(3, missing: [1]), from: first, to: &stream)
				== Settled(confirmed: [2]))
		#expect(apply(ack(3, missing: [1, 2]), from: first, to: &stream) == Settled())
		#expect(apply(ack(3), from: first, to: &stream) == Settled(confirmed: [1]))
	}

	/// The procedures of an acknowledgement's sender and receiver as they are written, over every
	/// frame ever sent.
	private struct Model {
		enum State {
			case unconfirmed, confirmed, lost, closed
		}

		/// An entry's value, told apart from an equal one about another view of the stream.
		struct Entry: Equatable {
			let view: UInt64
			let ack: Ack
		}

		struct Frame {
			let seats: [UInt64: LineageID]
			let entries: [UInt64: Entry]
			var states: [UInt64: State]
		}

		/// The frame numbered `seq` is at `seq - 1`.
		var frames: [Frame] = []

		/// Records a frame, and returns the `acks` it has to carry.
		mutating func send(
			toSeats seats: [UInt64: LineageID], acknowledging received: StreamBook
		) -> [UInt64: Ack] {
			var entries: [UInt64: Entry] = [:]
			for member: UInt64 in [1, 2] {
				guard let view = received.view(of: member),
					view.lineage == seats[member], let ack = Ack(view: view)
				else { continue }
				let entry = Entry(view: view.ordinal, ack: ack)
				let isConfirmed = frames.contains {
					$0.entries[member] == entry
						&& $0.states[member] == .confirmed
				}
				if !isConfirmed {
					entries[member] = entry
				}
			}
			frames.append(
				Frame(
					seats: seats, entries: entries,
					states: [1: .unconfirmed, 2: .unconfirmed]))
			return entries.mapValues(\.ack)
		}

		/// Applies an entry that marks `missing`, and returns the numbers it confirms and loses.
		mutating func apply(
			high: UInt64, missing: Set<UInt64>, from member: UInt64,
			in lineage: LineageID
		) -> Settled {
			var settled = Settled()
			for index in frames.indices {
				let seq = UInt64(index) + 1
				guard seq <= high, high - seq <= 1024,
					frames[index].seats[member] == lineage
				else { continue }
				switch (frames[index].states[member]!, missing.contains(seq)) {
				case (.unconfirmed, false), (.lost, false):
					frames[index].states[member] = .confirmed
					settled.confirmed.append(seq)
				case (.unconfirmed, true):
					frames[index].states[member] = .lost
					settled.lost.append(seq)
				case (.lost, true), (.confirmed, _), (.closed, _):
					break
				}
			}
			return settled
		}

		/// Whether a frame too low for an entry with `high` is still open for `member`.
		func hasOpenFrame(below high: UInt64, for member: UInt64) -> Bool {
			high > 1024
				&& frames.prefix(Int(clamping: high - 1025)).contains {
					[.unconfirmed, .lost].contains($0.states[member])
				}
		}

		mutating func close(to member: UInt64) {
			for index in frames.indices where frames[index].states[member] != .confirmed
			{
				frames[index].states[member] = .closed
			}
		}
	}

	@Test(
		"Any sequence of frames, entries and changes settles and acknowledges what the procedure does"
	)
	func followsTheProcedureInAnySequence() throws {
		var generator = SeededGenerator(seed: 2)
		var confirmedCount = 0
		var lostCount = 0
		var stoppedCount = 0
		var otherSeatCount = 0
		var belowWindowCount = 0
		for round in 0..<40 {
			var stream = stream()
			var book = StreamBook()
			var model = Model()
			var senders = [1: first, 2: second] as [UInt64: SenderContext]
			var oldSenders: [SenderContext] = []
			var nextLineage: UInt8 = 3

			for step in 0..<150 {
				// Some rounds send enough for the window to leave frames behind.
				let isBurst = round % 8 == 0 && step == 50
				let member = UInt64.random(in: 1...2, using: &generator)
				let sender = try #require(senders[member])
				switch isBurst ? 0 : Int.random(in: 0..<100, using: &generator) {
				case 0..<35:
					for _ in 0..<(isBurst ? 1100 : 1) {
						var seats = senders.mapValues(\.lineage)
						// A lineage that no view is of, so nothing it sends is taken.
						if Int.random(in: 0..<10, using: &generator) == 0 {
							seats[member] = lineage(255)
							otherSeatCount += 1
						}
						let expected = model.send(
							toSeats: seats, acknowledging: book)
						let acks = send(
							on: &stream,
							toSeats: seats.merging([0: lineage(0)]) {
								$1
							},
							acknowledging: book)
						#expect(acks == expected)
						for (other, seat) in seats
						where acks[other] == nil && seat != lineage(255) {
							let highest = book.view(of: other)?.highest
							stoppedCount += highest == nil ? 0 : 1
						}
					}
				case 35..<55:
					let highest = book.view(of: member)?.highest ?? 0
					let isJump = Int.random(in: 0..<30, using: &generator) == 0
					let seq = UInt64.random(
						in: 1...(highest + (isJump ? 1500 : 3)),
						using: &generator)
					#expect(book.receive(seq, from: sender) != nil)
				case 55..<95:
					let last = stream.lastSeq
					let high =
						[
							0, last, .max,
							.random(
								in: 0...(last + 3),
								using: &generator),
						]
						.randomElement(using: &generator)!
					let share = [0, 0.1, 0.5, 1].randomElement(
						using: &generator)!
					let lowest = max(high - min(high, 1024), 1)
					let missing = (lowest..<max(high, lowest)).filter { _ in
						Double.random(in: 0..<1, using: &generator) < share
					}
					let isOld = Int.random(in: 0..<5, using: &generator) == 0
					let acker =
						(isOld
							? oldSenders.randomElement(
								using: &generator) : nil)
						?? sender
					let expected = model.apply(
						high: high, missing: Set(missing),
						from: acker.member,
						in: acker.lineage)
					let settled = apply(
						ack(high, missing: missing), from: acker,
						to: &stream)
					#expect(settled == expected)
					if high != .max,
						model.hasOpenFrame(below: high, for: acker.member)
					{
						belowWindowCount += 1
					}
					confirmedCount += settled.confirmed.count
					lostCount += settled.lost.count
				default:
					let isReopened = Bool.random(using: &generator)
					let newLineage =
						isReopened ? sender.lineage : lineage(nextLineage)
					if !isReopened {
						oldSenders.append(sender)
						nextLineage += 1
					}
					let depth = sender.formationDepth + 1
					senders[member] = SenderContext(
						member: member, lineage: newLineage,
						formationDepth: depth)
					_ = book.restartStream(
						of: member, from: sender.lineage, to: newLineage,
						atDepth: depth)
					stream.closeFrames(to: member)
					model.close(to: member)
				}
			}
		}
		// The random events reached every case.
		#expect(min(confirmedCount, lostCount, stoppedCount, otherSeatCount) > 100)
		#expect(belowWindowCount > 10)
	}

	@Test("An entry counts only for frames sent to the lineage it comes from")
	func ignoresOtherLineagesOfTheAcker() {
		var stream = stream(sending: 1)
		_ = send(on: &stream, toSeats: seats(first: lineage(3)))
		_ = send(on: &stream)
		let successor = SenderContext(number: 1, lineage: lineage(3))
		#expect(
			apply(ack(3, missing: [1]), from: successor, to: &stream)
				== Settled(confirmed: [2]))
		#expect(
			apply(ack(3, missing: [1, 2]), from: first, to: &stream)
				== Settled(confirmed: [3], lost: [1]))
	}

	@Test("An entry on a session where this member has another lineage is about another stream")
	func ignoresEntriesForAnotherOwnLineage() {
		var stream = stream(sending: 2)
		let entry: [UInt64: Ack] = [0: ack(2, missing: [1])]
		#expect(
			settled(stream.apply(entry, from: first, ownLineage: lineage(9)))
				== Settled())
		#expect(
			settled(stream.apply(entry, from: first, ownLineage: lineage(0)))
				== Settled(confirmed: [2], lost: [1]))
	}

	@Test("Entries for other members and for indexes outside the cohort are ignored")
	func readsOnlyItsOwnEntry() {
		var stream = stream(sending: 2)
		let others: [UInt64: Ack] = [
			1: ack(2), 2: ack(2, missing: [1]), 3: ack(2), .max: ack(1),
		]
		#expect(
			settled(stream.apply(others, from: first, ownLineage: lineage(0)))
				== Settled())
		#expect(
			settled(stream.apply([:], from: first, ownLineage: lineage(0))) == Settled()
		)

		let all = others.merging([0: ack(1)]) { $1 }
		// A sender outside the cohort, or this member itself, is sent nothing.
		for sender in [SenderContext(number: 3), SenderContext(number: 0)] {
			#expect(
				settled(stream.apply(all, from: sender, ownLineage: lineage(0)))
					== Settled())
		}
		#expect(
			settled(stream.apply(all, from: first, ownLineage: lineage(0)))
				== Settled(confirmed: [1]))
	}

	@Test("A frame is confirmed or lost for each member apart")
	func keepsMembersApart() {
		var stream = stream(sending: 2)
		#expect(apply(ack(2), from: first, to: &stream) == Settled(confirmed: [1, 2]))
		#expect(
			apply(ack(2, missing: [1]), from: second, to: &stream)
				== Settled(confirmed: [2], lost: [1]))
		#expect(apply(ack(2, missing: [1]), from: first, to: &stream) == Settled())
		#expect(apply(ack(2), from: second, to: &stream) == Settled(confirmed: [1]))
	}

	@Test(
		"After a discontinuous change, no entry changes a frame sent before it, in any lineage"
	)
	func closesFrames() {
		for successor in [lineage(1), lineage(3)] {
			var stream = stream(sending: 3)
			#expect(
				apply(ack(2, missing: [1]), from: first, to: &stream)
					== Settled(confirmed: [2], lost: [1]))
			stream.closeFrames(to: 1)
			_ = send(
				on: &stream, toSeats: seats(first: successor))

			let sender = SenderContext(number: 1, lineage: successor, formationDepth: 1)
			#expect(
				apply(ack(5, missing: [1, 2, 3, 4]), from: sender, to: &stream)
					== Settled(lost: [4]))
			#expect(apply(ack(4), from: sender, to: &stream) == Settled(confirmed: [4]))
			#expect(apply(ack(4), from: first, to: &stream) == Settled())
			#expect(
				apply(ack(4), from: second, to: &stream)
					== Settled(confirmed: [1, 2, 3, 4]))
		}
	}

	@Test("A frame confirmed by or closed for every member is no longer stored")
	func forgetsSettledFrames() throws {
		func encoded(_ stream: SentStream<String>) throws -> String {
			String(decoding: try JSONEncoder().encode(stream), as: UTF8.self)
		}

		var stream = stream(sending: 100)
		#expect(try encoded(stream).contains(slot(100)))
		_ = apply(ack(100), from: first, to: &stream)
		#expect(try encoded(stream).contains(slot(100)))
		_ = apply(ack(100), from: second, to: &stream)
		let afterOneHundred = try encoded(stream)
		#expect(!afterOneHundred.contains("slot"))

		for _ in 100..<999 {
			_ = send(on: &stream)
		}
		_ = apply(ack(999), from: first, to: &stream)
		_ = apply(ack(999), from: second, to: &stream)
		// The last number is as long as before.
		#expect(try encoded(stream).count == afterOneHundred.count)

		_ = send(on: &stream)
		_ = apply(ack(1000), from: first, to: &stream)
		stream.closeFrames(to: 2)
		#expect(try !encoded(stream).contains("slot"))
		_ = send(on: &stream)
		stream.closeFrames(to: 1)
		#expect(try encoded(stream).contains(slot(1001)))
		stream.closeFrames(to: 2)
		#expect(try !encoded(stream).contains("slot"))

		// There is nobody to confirm a frame in a session without another member.
		_ = send(on: &stream, toSeats: [0: lineage(0)])
		#expect(try !encoded(stream).contains("slot"))
	}

	// MARK: Acknowledging

	@Test("An entry is on every frame until its member confirms one that carried its value")
	func repeatsAnEntryUntilConfirmed() {
		// Frames 1 and 2 are sent before there is anything to acknowledge.
		var stream = stream(sending: 2)
		let book = book(taking: 1...3, from: first)
		for _ in 3...5 {
			#expect(send(on: &stream, acknowledging: book) == [1: ack(3)])
		}
		#expect(apply(ack(2), from: first, to: &stream) == Settled(confirmed: [1, 2]))
		#expect(send(on: &stream, acknowledging: book) == [1: ack(3)])
		// Passed, but lost.
		#expect(
			apply(ack(7, missing: [3, 4, 5, 6]), from: first, to: &stream)
				== Settled(lost: [3, 4, 5, 6]))
		#expect(send(on: &stream, acknowledging: book) == [1: ack(3)])

		#expect(
			apply(ack(4, missing: [3]), from: first, to: &stream)
				== Settled(confirmed: [4]))
		for _ in 8...9 {
			#expect(send(on: &stream, acknowledging: book) == [:])
		}
	}

	@Test("An entry whose value changed is sent until the new value is confirmed")
	func sendsAChangedEntryAgain() {
		var stream = stream()
		var book = book(taking: 1...1, from: first)
		#expect(send(on: &stream, acknowledging: book) == [1: ack(1)])

		#expect(book.receive(3, from: first) != nil)
		#expect(send(on: &stream, acknowledging: book) == [1: ack(3, missing: [2])])
		#expect(apply(ack(1), from: first, to: &stream) == Settled(confirmed: [1]))
		#expect(send(on: &stream, acknowledging: book) == [1: ack(3, missing: [2])])
		#expect(apply(ack(3), from: first, to: &stream) == Settled(confirmed: [2, 3]))
		#expect(send(on: &stream, acknowledging: book) == [:])

		// The late frame changes the marks, not the highest number.
		#expect(book.receive(2, from: first) != nil)
		#expect(send(on: &stream, acknowledging: book) == [1: ack(3)])
		#expect(apply(ack(4), from: first, to: &stream) == Settled(confirmed: [4]))
		#expect(send(on: &stream, acknowledging: book) == [1: ack(3)])
		#expect(apply(ack(6), from: first, to: &stream) == Settled(confirmed: [5, 6]))
		#expect(send(on: &stream, acknowledging: book) == [:])
	}

	@Test("Only the member an entry is about stops it")
	func ignoresConfirmationByOthers() {
		var stream = stream()
		var book = book(taking: 1...2, from: first)
		#expect(book.receive(1, from: second) != nil)
		#expect(send(on: &stream, acknowledging: book) == [1: ack(2), 2: ack(1)])
		#expect(apply(ack(1), from: second, to: &stream) == Settled(confirmed: [1]))
		#expect(send(on: &stream, acknowledging: book) == [1: ack(2)])
		#expect(apply(ack(2), from: first, to: &stream) == Settled(confirmed: [1, 2]))
		#expect(send(on: &stream, acknowledging: book) == [:])
	}

	@Test(
		"Itself, a member it has heard nothing from and a lineage it has no view of get no entry"
	)
	func omitsEntriesItMustNotSend() {
		var stream = stream()
		var book = book(taking: 1...1, from: SenderContext(number: 0))
		#expect(send(on: &stream, acknowledging: book) == [:])
		#expect(book.receive(1, from: first) != nil)
		_ = book.restartStream(of: 2, from: lineage(2), to: lineage(2), atDepth: 1)
		#expect(
			send(
				on: &stream,
				toSeats: seats(first: lineage(3)),
				acknowledging: book) == [:])
		// Not a member of the session.
		#expect(
			send(
				on: &stream, toSeats: [0: lineage(0), 2: lineage(2)],
				acknowledging: book) == [:])
		#expect(send(on: &stream, acknowledging: book) == [1: ack(1)])
	}

	@Test("After a discontinuous change, no frame sent before it can stop an entry")
	func acknowledgesTheNewStreamAfresh() {
		for successor in [lineage(1), lineage(3)] {
			for isConfirmedBefore in [true, false] {
				var stream = stream()
				var book = book(taking: 1...1, from: first)
				#expect(send(on: &stream, acknowledging: book) == [1: ack(1)])
				if isConfirmedBefore {
					#expect(
						apply(ack(1), from: first, to: &stream)
							== Settled(confirmed: [1]))
				}

				_ = book.restartStream(
					of: 1, from: lineage(1), to: successor, atDepth: 1)
				stream.closeFrames(to: 1)
				let seats = self.seats(first: successor)
				#expect(
					send(on: &stream, toSeats: seats, acknowledging: book)
						== [:])

				// The same value as before the change, about another stream or view.
				let sender = SenderContext(
					number: 1, lineage: successor, formationDepth: 1)
				#expect(book.receive(1, from: sender) != nil)
				#expect(
					send(on: &stream, toSeats: seats, acknowledging: book)
						== [1: ack(1)])
				#expect(
					apply(ack(2), from: sender, to: &stream)
						== Settled(confirmed: [2]))
				#expect(
					send(on: &stream, toSeats: seats, acknowledging: book)
						== [1: ack(1)])
				#expect(
					apply(ack(3, missing: [2]), from: sender, to: &stream)
						== Settled(confirmed: [3]))
				#expect(
					send(on: &stream, toSeats: seats, acknowledging: book)
						== [:])
			}
		}
	}

	@Test("A stored stream goes on where it was, on both sides")
	func survivesStorage() throws {
		var stream = stream()
		let book = book(taking: 1...2, from: first)
		for _ in 1...3 {
			#expect(send(on: &stream, acknowledging: book) == [1: ack(2)])
		}
		#expect(
			apply(ack(4, missing: [1, 2, 3]), from: first, to: &stream)
				== Settled(lost: [1, 2, 3]))
		stream = try stored(stream)
		// Lost was already told, and still turns into confirmed.
		#expect(apply(ack(4, missing: [1, 2, 3]), from: first, to: &stream) == Settled())
		#expect(send(on: &stream, acknowledging: book) == [1: ack(2)])
		#expect(
			apply(ack(3, missing: [1, 2]), from: first, to: &stream)
				== Settled(confirmed: [3]))
		stream = try stored(stream)
		#expect(send(on: &stream, acknowledging: book) == [:])
		#expect(
			apply(ack(5), from: second, to: &stream)
				== Settled(confirmed: [1, 2, 3, 4, 5]))
		#expect(
			apply(ack(5), from: first, to: &stream) == Settled(confirmed: [1, 2, 4, 5]))
	}

	@Test(
		"A standing grant is sent until a frame that carried it is confirmed, not only passed"
	)
	func endsAStandingGrant() {
		var stream = stream()
		var grants = GrantBook(
			ownIndex: 0, memberCount: 3, standingGrant: MailboxKey(number: 1))
		func sendsStandingGrant() -> Bool {
			_ = send(on: &stream)
			return grants.includeStandingGrant(inFrame: stream.lastSeq) != nil
		}
		func receive(_ ack: Ack, from sender: SenderContext) {
			for seq in apply(ack, from: sender, to: &stream).confirmed {
				grants.recordConfirmation(ofFrame: seq, by: sender.member)
			}
		}

		#expect(sendsStandingGrant())
		receive(ack(1), from: first)
		#expect(sendsStandingGrant())
		receive(ack(3, missing: [1, 2]), from: second)
		#expect(sendsStandingGrant())
		receive(ack(3), from: SenderContext(number: 2, lineage: lineage(3)))
		#expect(sendsStandingGrant())
		receive(ack(4, missing: [1, 2, 3]), from: second)
		#expect(!sendsStandingGrant())
	}
}
