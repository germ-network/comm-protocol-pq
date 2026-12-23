import Foundation
import Testing

@testable import CommProtocol

struct SlotBookTests {
	private let carolDID = DID("did:plc:carol")!

	private var cohort: Cohort {
		Cohort([aliceDID, bobDID, carolDID])
	}

	/// A write at place `seq` of the view `view`. Two that are the same but for `variant` differ
	/// only in their salt.
	private func write(
		_ media: Body.Media = .plainText("hi"), by author: DID = aliceDID, view: UInt64 = 0,
		seq: UInt64, replacing replaced: Write? = nil, answering target: Write? = nil,
		as disposition: Body.Disposition = .render, fallback: String? = nil,
		sentAt: UInt64 = 0, variant: UInt64 = 0
	) throws -> Write {
		let salt = [view << 32 | seq, variant].reduce(Data()) { salt, number in
			withUnsafeBytes(of: number.bigEndian) { salt + $0 }
		}
		let content = try #require(
			Content(
				salt: salt, sentAt: sentAt,
				body: Body(media, disposition: disposition),
				inReplyTo: target?.reference, replaces: replaced?.reference,
				fallback: fallback))
		return try Write(
			StrictCBOR.encode(content), by: author, in: cohort, viewOrdinal: view,
			seq: seq)
	}

	private func reaction(
		_ text: String, by author: DID = bobDID, _ seq: UInt64, to target: Write
	) throws -> Write {
		try write(.plainText(text), by: author, seq: seq, answering: target, as: .reaction)
	}

	private func book(applying writes: [Write]) -> SlotBook {
		var book = SlotBook()
		for write in writes {
			book.apply(write)
		}
		return book
	}

	private func orders<T>(of items: [T]) -> [[T]] {
		guard let first = items.first else { return [[]] }
		return orders(of: Array(items.dropFirst())).flatMap { rest in
			(0...rest.count).map { Array(rest[..<$0]) + [first] + rest[$0...] }
		}
	}

	/// Applies `writes` in every order, and returns the book they all make.
	private func bookInAnyOrder(applying writes: [Write]) throws -> SlotBook {
		let books = Set(orders(of: writes).map(book(applying:)))
		#expect(books.count == 1)
		return try #require(books.first)
	}

	/// The message made of `writes`, the last of which is the latest.
	private func message(
		_ writes: [Write], oldest: Write? = nil, isEdited: Bool = false
	) -> Message {
		Message(
			oldest: (oldest ?? writes[0]).reference, latest: writes.last!,
			isEdited: isEdited, instances: Set(writes.map(\.reference)))
	}

	// MARK: Order of writes

	@Test(
		"A later view, then a higher number, then the greater reference makes the later write"
	)
	func ordersWrites() throws {
		let sameNumber = try (0..<8).map { try write(view: 1, seq: 2, variant: $0) }
			.sorted { $0.reference.bytes.lexicographicallyPrecedes($1.reference.bytes) }
		let ascending =
			try [
				write(view: 0, seq: 1), write(view: 0, seq: .max >> 33),
				write(view: 1, seq: 1),
			]
			+ sameNumber + [
				write(view: 1, seq: 3), write(view: 2, seq: 0),
				write(view: 10, seq: 0),
			]
		for (index, earlier) in ascending.enumerated() {
			#expect(!(earlier < earlier))
			for later in ascending[(index + 1)...] {
				#expect(earlier < later)
				#expect(!(later < earlier))
			}
		}
	}

	@Test("The sender's clock plays no part in the order")
	func ignoresSentAt() throws {
		let first = try write(.plainText("a"), seq: 1, sentAt: 9)
		let edit = try write(.plainText("b"), seq: 2, replacing: first, sentAt: 5)
		let messages = try bookInAnyOrder(applying: [first, edit])
		#expect(messages.message(named: first.reference)?.latest == edit)
	}

	/// Across a change of lineage and two reopened views, with old sessions' frames coming late,
	/// two writes with one number, and frames that come twice.
	@Test("Every order of delivery ends in the same messages and reactions")
	func convergesUnderAnyDeliveryOrder() throws {
		var joined = 0
		var rootless = 0
		var reacted = 0
		var tied = 0
		for seed: UInt64 in 0..<60 {
			var generator = SeededGenerator(seed: seed)
			let scenario = try Scenario(seed: seed, using: &generator)
			let expected = scenario.expected()
			joined += expected.messages.count { $0.instances.count > 2 && $0.isEdited }
			rootless += expected.messages.count { !$0.instances.contains($0.oldest) }
			reacted += expected.reactions.count { !$0.isEmpty }
			tied += expected.ties

			var books: Set<SlotBook> = []
			for _ in 0..<12 {
				books.insert(try scenario.deliver(using: &generator))
			}
			#expect(books.count == 1, "seed \(seed)")
			for book in books {
				for (message, reactions) in zip(
					expected.messages, expected.reactions)
				{
					for instance in message.instances {
						#expect(
							book.message(named: instance) == message,
							"seed \(seed)")
						#expect(
							book.reactions(toMessageNamed: instance)
								== reactions, "seed \(seed)")
					}
				}
				for lost in scenario.lost {
					#expect(book.message(named: lost) == nil, "seed \(seed)")
					#expect(
						book.reactions(toMessageNamed: lost).isEmpty,
						"seed \(seed)")
				}
			}
		}
		// The scenarios do reach what they are for.
		#expect(joined > 20)
		#expect(rootless > 20)
		#expect(reacted > 20)
		#expect(tied > 20)
	}

	// MARK: Messages

	@Test("Writes join one message by what they replace, whichever comes first")
	func joinsInstances() throws {
		let first = try write(seq: 1)
		let second = try write(seq: 2, replacing: first)
		let third = try write(seq: 3, replacing: second)
		let fourth = try write(seq: 4, replacing: first)
		let other = try write(seq: 5)
		let writes = [first, second, third, fourth]
		let book = try bookInAnyOrder(applying: writes + [other])
		for write in writes {
			#expect(book.message(named: write.reference) == message(writes))
		}
		#expect(book.message(named: other.reference) == message([other]))

		// The same content in a later frame is the same write, sent again.
		let again = try Write(
			StrictCBOR.encode(first.content), by: aliceDID, in: cohort, viewOrdinal: 0,
			seq: 9)
		#expect(again.reference == first.reference)
		let resent = try bookInAnyOrder(applying: [first, second, again])
		#expect(
			resent.message(named: second.reference)
				== message([second, again], oldest: first))
	}

	@Test("Two groups of writes become one message when the write that links them arrives")
	func joinsGroupsLate() throws {
		let first = try write(.plainText("a"), seq: 1)
		let second = try write(.plainText("a"), seq: 2, replacing: first)
		let link = try write(.plainText("b"), seq: 3, replacing: second)
		let fourth = try write(.plainText("b"), seq: 4, replacing: link)
		let fifth = try write(.plainText("b"), seq: 5, replacing: link)
		let early = try reaction("1", 1, to: first)
		let late = try reaction("2", 2, to: fifth)

		var book = try bookInAnyOrder(applying: [first, second, fourth, fifth, early, late])
		#expect(book.message(named: first.reference) == message([first, second]))
		#expect(
			book.message(named: fourth.reference)
				== message([fourth, fifth], oldest: link))
		#expect(book.reactions(toMessageNamed: second.reference) == [bobDID: early])
		#expect(book.reactions(toMessageNamed: fourth.reference) == [bobDID: late])

		book.apply(link)
		let writes = [first, second, link, fourth, fifth]
		for write in writes {
			#expect(
				book.message(named: write.reference)
					== message(writes, isEdited: true))
			#expect(book.reactions(toMessageNamed: write.reference) == [bobDID: late])
		}
	}

	@Test("The oldest instance is the end of the chain of replaced writes, held or not")
	func findsTheOldestInstance() throws {
		let first = try write(seq: 1)
		let second = try write(seq: 2, replacing: first)
		let third = try write(seq: 3, replacing: second)
		var book = book(applying: [third])
		#expect(book.message(named: third.reference) == message([third], oldest: second))
		book.apply(second)
		#expect(
			book.message(named: third.reference)
				== message([second, third], oldest: first))
		#expect(book.message(named: first.reference) == nil)
		book.apply(first)
		#expect(book.message(named: third.reference) == message([first, second, third]))
	}

	@Test(
		"A write that replaces another member's message makes one of its own and leaves that alone"
	)
	func keepsAuthorsApart() throws {
		let theirs = try write(.plainText("theirs"), by: bobDID, seq: 1)
		let claim = try write(.plainText("mine"), seq: 5, replacing: theirs)
		let edit = try write(.plainText("mine too"), seq: 6, replacing: claim)
		// Each message has the only or the latest reaction of a member, so that neither can draw
		// the other's unseen.
		let toTheirs = try reaction("1", by: carolDID, 3, to: theirs)
		let toClaim = try reaction("2", by: carolDID, 2, to: claim)
		let alsoToClaim = try reaction("3", 4, to: claim)

		let mine = message([claim, edit], oldest: theirs, isEdited: true)
		for order in orders(of: [theirs, claim, edit, toTheirs, toClaim, alsoToClaim]) {
			let book = book(applying: order)
			#expect(book.message(named: theirs.reference) == message([theirs]))
			#expect(book.message(named: claim.reference) == mine)
			#expect(book.message(named: edit.reference) == mine)
			#expect(
				book.reactions(toMessageNamed: theirs.reference) == [
					carolDID: toTheirs
				])
			#expect(
				book.reactions(toMessageNamed: edit.reference) == [
					carolDID: toClaim, bobDID: alsoToClaim,
				])
		}

		let theirEdit = try write(
			.plainText("theirs, edited"), by: bobDID, seq: 2, replacing: theirs)
		let book = try bookInAnyOrder(applying: [theirs, claim, edit, theirEdit])
		#expect(book.message(named: edit.reference) == mine)
		#expect(
			book.message(named: theirs.reference)
				== message([theirs, theirEdit], isEdited: true))

		// Only an author's own writes are followed.
		let claimOfEdit = try write(seq: 7, replacing: theirEdit)
		let other = try bookInAnyOrder(applying: [theirs, theirEdit, claimOfEdit])
		#expect(
			other.message(named: claimOfEdit.reference)
				== message([claimOfEdit], oldest: theirEdit))
	}

	@Test("An author still edits a message after starting a new lineage")
	func editsAcrossLineages() throws {
		let first = try write(.plainText("a"), seq: 41)
		let edit = try write(.plainText("b"), view: 1, seq: 1, replacing: first)
		let late = try write(.plainText("c"), seq: 42, replacing: first)
		let book = try bookInAnyOrder(applying: [first, edit, late])
		#expect(
			book.message(named: first.reference)
				== message([first, late, edit], isEdited: true))
	}

	@Test(
		"Only a message held with two different contents is edited, so a repair is not an edit"
	)
	func tellsEditsFromRepairs() throws {
		let target = try write(by: bobDID, seq: 1)
		let first = try write(seq: 1, answering: target, fallback: "f", sentAt: 1)
		let repairs = try [
			write(
				seq: 2, replacing: first, answering: target, fallback: "f",
				sentAt: 2),
			write(seq: 3, answering: target, fallback: "f", sentAt: 3),
			write(
				seq: 4, replacing: first, answering: target, fallback: "f",
				sentAt: 3),
		]
		// The second repair replaces nothing, so it is a message of its own.
		let repaired = try bookInAnyOrder(applying: [first] + repairs)
		#expect(
			repaired.message(named: first.reference)
				== message([first, repairs[0], repairs[2]]))
		#expect(repaired.message(named: repairs[1].reference) == message([repairs[1]]))

		let edits = try [
			write(
				.plainText("ho"), seq: 3, replacing: first, answering: target,
				fallback: "f"),
			write(
				.markdown("hi"), seq: 3, replacing: first, answering: target,
				fallback: "f"),
			write(seq: 3, replacing: first, answering: first, fallback: "f"),
			write(seq: 3, replacing: first, fallback: "f"),
			write(seq: 3, replacing: first, answering: target, fallback: "g"),
			write(seq: 3, replacing: first, answering: target),
		]
		for edit in edits {
			// The last write has the first one's content again.
			let writes = [first, repairs[0], edit, repairs[2]]
			let book = try bookInAnyOrder(applying: writes)
			#expect(
				book.message(named: first.reference)
					== message(writes, isEdited: true))
			// Without the edit, nothing tells that there was one.
			#expect(
				self.book(applying: [first, repairs[2]])
					.message(named: first.reference)?.isEdited == false)
		}
	}

	@Test("A write that can't be rendered still replaces what came before")
	func appliesUnrenderableWrites() throws {
		let first = try write(seq: 1)
		let edit = try write(
			.unrenderable(type: 9), seq: 2, replacing: first,
			fallback: "Update to see this")
		let book = try bookInAnyOrder(applying: [first, edit])
		#expect(
			book.message(named: first.reference)
				== message([first, edit], isEdited: true))
	}

	@Test("A reference names nothing until its write is held, whoever replaces it")
	func leavesMissingWritesUnnamed() throws {
		let first = try write(seq: 1)
		let repair = try write(seq: 2, replacing: first)
		let claim = try write(by: carolDID, seq: 1, replacing: first)
		let like = try reaction("1", 1, to: first)
		let reply = try write(by: bobDID, seq: 2, answering: first)

		var book = try bookInAnyOrder(applying: [repair, claim, like, reply])
		#expect(book.message(named: first.reference) == nil)
		#expect(book.reactions(toMessageNamed: first.reference).isEmpty)
		#expect(book.message(named: repair.reference) == message([repair], oldest: first))
		#expect(book.reactions(toMessageNamed: repair.reference).isEmpty)
		#expect(book.message(named: reply.reference) == message([reply]))

		book.apply(first)
		#expect(book.message(named: first.reference) == message([first, repair]))
		#expect(book.reactions(toMessageNamed: first.reference) == [bobDID: like])
		#expect(book.reactions(toMessageNamed: repair.reference) == [bobDID: like])
		#expect(book.reactions(toMessageNamed: claim.reference).isEmpty)
		#expect(
			try bookInAnyOrder(applying: [first, repair, claim, like, reply]) == book)
	}

	// MARK: Reactions

	@Test("Each member has one reaction to a message, whichever instances it reacted to")
	func keepsOneReactionPerMember() throws {
		let first = try write(seq: 1)
		let edit = try write(.plainText("ho"), seq: 2, replacing: first)
		let other = try write(seq: 3)
		let older = try reaction("1", 1, to: edit)
		let newer = try reaction("2", 2, to: first)
		let carols = try reaction("3", by: carolDID, 1, to: edit)
		let own = try reaction("4", by: aliceDID, 4, to: first)
		let book = try bookInAnyOrder(
			applying: [first, edit, other, older, newer, carols, own])
		for write in [first, edit] {
			#expect(
				book.reactions(toMessageNamed: write.reference) == [
					bobDID: newer, carolDID: carols, aliceDID: own,
				])
		}
		#expect(book.reactions(toMessageNamed: other.reference).isEmpty)
		// A reaction is not a message.
		#expect(book.message(named: newer.reference) == nil)
	}

	@Test("An empty reaction removes the one before, and a later one sets it again")
	func removesReactions() throws {
		let first = try write(seq: 1)
		let edit = try write(.plainText("ho"), seq: 2, replacing: first)
		let set = try reaction("1", 1, to: first)
		let carols = try reaction("1", by: carolDID, 1, to: first)
		let removal = try reaction("", 2, to: edit)
		let again = try reaction("2", 3, to: first)

		let removed = try bookInAnyOrder(applying: [first, edit, set, carols, removal])
		#expect(removed.reactions(toMessageNamed: first.reference) == [carolDID: carols])
		let reset = try bookInAnyOrder(applying: [first, edit, set, removal, again])
		#expect(reset.reactions(toMessageNamed: first.reference) == [bobDID: again])

		// Only empty plain text removes one.
		for media: Body.Media in [.markdown(""), .unrenderable(type: 9)] {
			let odd = try write(
				media, by: bobDID, seq: 2, answering: first, as: .reaction,
				fallback: "f")
			let book = try bookInAnyOrder(applying: [first, set, odd])
			#expect(book.reactions(toMessageNamed: first.reference) == [bobDID: odd])
		}
	}

	@Test("A reaction can come before the message it is to")
	func keepsEarlyReactions() throws {
		let first = try write(seq: 1)
		let like = try reaction("1", 1, to: first)
		var book = book(applying: [like])
		#expect(book.reactions(toMessageNamed: first.reference).isEmpty)
		book.apply(first)
		#expect(book.reactions(toMessageNamed: first.reference) == [bobDID: like])
	}

	@Test("A reaction without `inReplyTo` changes nothing")
	func ignoresReactionsToNothing() throws {
		let first = try write(seq: 1)
		let toNothing = try write(.plainText("1"), by: bobDID, seq: 1, as: .reaction)
		// What a reaction replaces is not its target.
		let replacing = try write(
			.plainText("1"), by: bobDID, seq: 2, replacing: first, as: .reaction)
		#expect(book(applying: [first, toNothing, replacing]) == book(applying: [first]))
	}

	@Test(
		"Replacing another member's message, held or not, doesn't draw or remove its reactions"
	)
	func keepsReactionsWithTheirMessage() throws {
		let first = try write(seq: 1)
		let like = try reaction("1", 1, to: first)
		let claim = try write(by: carolDID, seq: 1, replacing: first)
		let removal = try reaction("", 2, to: claim)
		#expect(
			try bookInAnyOrder(applying: [first, like, claim])
				.reactions(toMessageNamed: claim.reference).isEmpty)

		var book = try bookInAnyOrder(applying: [like, claim, removal])
		#expect(book.reactions(toMessageNamed: claim.reference).isEmpty)
		book.apply(first)
		#expect(book.reactions(toMessageNamed: claim.reference).isEmpty)
		#expect(book.reactions(toMessageNamed: first.reference) == [bobDID: like])
		#expect(try bookInAnyOrder(applying: [first, like, claim, removal]) == book)
	}

	@Test("A stored book goes on where it was")
	func survivesStorage() throws {
		let first = try write(seq: 1)
		let link = try write(.markdown("*hi*"), seq: 2, replacing: first)
		let third = try write(
			.unrenderable(type: 9), view: 1, seq: 1, replacing: link, fallback: "f")
		let like = try reaction("1", 1, to: link)
		let applied = book(applying: [first, third, like])
		var stored = try JSONDecoder().decode(
			SlotBook.self, from: JSONEncoder().encode(applied))
		#expect(stored == applied)
		stored.apply(link)
		#expect(
			stored.message(named: first.reference)
				== message([first, link, third], isEdited: true))
		#expect(stored.reactions(toMessageNamed: first.reference) == [bobDID: like])
	}
}

/// What two members sent to a cohort while one identity key of each gave way to the next.
private struct Scenario {
	/// A frame, with what decides its place by the rules rather than by the library.
	struct Frame {
		let sender: SenderContext
		/// How many of its sender's changes its session was formed after.
		let era: Int
		let seq: UInt64
		let encoded: Data
		let content: Content
		let reference: MessageRef
	}

	/// What a receiver should hold: messages, and for each the reactions to it.
	struct Expected {
		var messages: [Message] = []
		var reactions: [[DID: Write]] = []
		/// How many messages have two latest writes with one number.
		var ties = 0
	}

	private struct Change {
		let lineage: Int
		let depth: UInt64
		/// The depths of the descriptors that sessions formed after it have.
		let sessions: ClosedRange<UInt64>
	}

	/// The first descriptor, two discontinuous changes that keep the lineage, and one that doesn't.
	private static let eras = [
		Change(lineage: 0, depth: 0, sessions: 0...3),
		Change(lineage: 0, depth: 4, sessions: 4...6),
		Change(lineage: 0, depth: 7, sessions: 7...8),
		Change(lineage: 1, depth: 0, sessions: 0...5),
	]

	private let seed: UInt64
	private let cohort = Cohort([aliceDID, bobDID])
	private var frames: [Frame] = []
	/// The messages sent that never arrive.
	private(set) var lost: Set<MessageRef> = []

	init(seed: UInt64, using generator: inout SeededGenerator) throws {
		self.seed = seed
		var lastSeqs: [LineageID: UInt64] = [:]
		var sent: [MessageRef] = []
		// Each author's last write to a message: where it ranks, and what it wrote to.
		var last: [UInt64: (era: Int, seq: UInt64, message: MessageRef)] = [:]
		for number: UInt64 in 0..<28 {
			let author = UInt64.random(in: 0...1, using: &generator)
			// Old sessions still send after a change, so in one lineage a frame of an earlier era
			// may have the higher number.
			var era = Int.random(in: 0..<Self.eras.count, using: &generator)
			// Now and then an author writes to that message again under the same number.
			let tie = Int.random(in: 0..<6, using: &generator) == 0 ? last[author] : nil
			if let tie { era = tie.era }
			let lineage = Self.lineage(Self.eras[era].lineage, of: author)
			let sender = SenderContext(
				member: author, lineage: lineage,
				formationDepth: .random(
					in: Self.eras[era].sessions, using: &generator))
			var seq = lastSeqs[lineage, default: 0]
			if seq == 0 || Int.random(in: 0..<5, using: &generator) > 0 { seq += 1 }
			lastSeqs[lineage] = seq
			if let tie { seq = tie.seq }

			let isReaction =
				tie == nil && Int.random(in: 0..<3, using: &generator) == 0
			let target = sent.randomElement(using: &generator)
			let isEdit = Int.random(in: 0..<4, using: &generator) > 0
			let isReply = Int.random(in: 0..<6, using: &generator) == 0
			let text = try #require(["", "a", "b"].randomElement(using: &generator))
			let content = try #require(
				Content(
					salt: withUnsafeBytes(of: number) { Data($0) }
						+ Data(count: 8),
					sentAt: .random(in: 0...9, using: &generator),
					body: Body(
						.plainText(text),
						disposition: isReaction ? .reaction : .render),
					inReplyTo: isReaction || isReply ? target : nil,
					replaces: tie?.message
						?? (!isReaction && isEdit
							? sent.randomElement(using: &generator)
							: nil)))
			let encoded = try StrictCBOR.encode(content)
			let reference = try Write(
				encoded, by: cohort.members[Int(author)], in: cohort,
				viewOrdinal: 0,
				seq: seq
			).reference
			if !isReaction {
				sent.append(reference)
				last[author] = (era, seq, content.replaces ?? reference)
			}
			if Int.random(in: 0..<8, using: &generator) == 0 {
				if !isReaction { lost.insert(reference) }
			} else {
				frames.append(
					Frame(
						sender: sender, era: era, seq: seq,
						encoded: encoded,
						content: content, reference: reference))
			}
		}
	}

	private static func lineage(_ number: Int, of member: UInt64) -> LineageID {
		CommProtocolTests.lineage(UInt8(number) * 2 + UInt8(member))
	}

	/// Returns the book of a receiver that takes the frames in a random order, some of them twice.
	///
	/// Changes keep their order, and a frame comes after the change that its session follows.
	func deliver(using generator: inout SeededGenerator) throws -> SlotBook {
		enum Event {
			case change(member: UInt64, era: Int)
			case frame(Frame)
		}
		var events: [(time: Double, event: Event)] = []
		var changeTimes: [[Double]] = []
		for member: UInt64 in 0...1 {
			let times =
				[0]
				+ (1..<Self.eras.count).map { _ in
					Double.random(in: 0..<1, using: &generator)
				}.sorted()
			changeTimes.append(times)
			for era in 1..<Self.eras.count {
				events.append((times[era], .change(member: member, era: era)))
			}
		}
		let repeated = frames.filter { _ in Int.random(in: 0..<4, using: &generator) == 0 }
		for frame in frames + repeated {
			let earliest = changeTimes[Int(frame.sender.member)][frame.era].nextUp
			events.append(
				(.random(in: earliest...2, using: &generator), .frame(frame)))
		}

		var streams = StreamBook()
		var slots = SlotBook()
		for (_, event) in events.sorted(by: { $0.time < $1.time }) {
			switch event {
			case .change(let member, let era):
				_ = streams.restartStream(
					of: member,
					from: Self.lineage(Self.eras[era - 1].lineage, of: member),
					to: Self.lineage(Self.eras[era].lineage, of: member),
					atDepth: Self.eras[era].depth)
			case .frame(let frame):
				_ = streams.receive(frame.seq, from: frame.sender)
				let ordinal = try #require(streams.viewOrdinal(for: frame.sender))
				slots.apply(
					try Write(
						frame.encoded,
						by: cohort.members[Int(frame.sender.member)],
						in: cohort, viewOrdinal: ordinal, seq: frame.seq))
			}
		}
		return slots
	}

	/// Works out the outcome from all frames at once.
	func expected() -> Expected {
		var expected = Expected()
		for member: UInt64 in 0...1 {
			let writes = frames.filter {
				$0.sender.member == member && $0.content.body.disposition == .render
			}
			// The writes and the references they replace, in groups that are connected.
			var groups = writes.map {
				Set([$0.reference, $0.content.replaces].compactMap(\.self))
			}
			var index = 0
			while index < groups.count {
				if let other = groups.indices.first(where: {
					$0 > index && !groups[$0].isDisjoint(with: groups[index])
				}) {
					groups[index].formUnion(groups.remove(at: other))
				} else {
					index += 1
				}
			}
			for group in groups {
				let held = writes.filter { group.contains($0.reference) }
				let replacing = held.filter { $0.content.replaces != nil }
				let oldest = group.subtracting(replacing.map(\.reference))
				#expect(oldest.count == 1, "seed \(seed)")
				let states = held.map {
					[
						"\($0.content.body)",
						$0.content.inReplyTo?.bytes.base64EncodedString()
							?? "",
					]
				}
				let instances = Set(held.map(\.reference))
				let last = held.map { [UInt64($0.era), $0.seq] }.max {
					$0.lexicographicallyPrecedes($1)
				}
				if held.count(where: { [UInt64($0.era), $0.seq] == last }) > 1 {
					expected.ties += 1
				}
				expected.messages.append(
					Message(
						oldest: oldest.first!, latest: latest(of: held),
						isEdited: Set(states).count > 1,
						instances: instances))
				expected.reactions.append(reactions(to: instances))
			}
		}
		return expected
	}

	private func reactions(to instances: Set<MessageRef>) -> [DID: Write] {
		let reactions = frames.filter {
			$0.content.body.disposition == .reaction
				&& $0.content.inReplyTo.map(instances.contains) == true
		}
		return Dictionary(grouping: reactions) { cohort.members[Int($0.sender.member)] }
			.mapValues(latest)
			.filter { $0.value.content.body.media != .plainText("") }
	}

	private func latest(of frames: [Frame]) -> Write {
		let latest = frames.max {
			($0.era, $0.seq, hex($0.reference)) < ($1.era, $1.seq, hex($1.reference))
		}!
		return try! Write(
			latest.encoded, by: cohort.members[Int(latest.sender.member)], in: cohort,
			viewOrdinal: UInt64(latest.era), seq: latest.seq)
	}

	private func hex(_ reference: MessageRef) -> String {
		reference.bytes.map { String($0 >> 4, radix: 16) + String($0 & 15, radix: 16) }
			.joined()
	}
}
