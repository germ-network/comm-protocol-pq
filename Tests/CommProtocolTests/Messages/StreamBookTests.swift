import Foundation
import Testing

@testable import CommProtocol

struct StreamBookTests {
	private let lineage = CommProtocolTests.lineage(1)
	private let otherLineage = CommProtocolTests.lineage(2)

	/// A sender in `lineage`, unless another is given.
	private func sender(
		_ member: UInt64 = 1, in lineage: LineageID? = nil, depth: UInt64 = 0
	) -> SenderContext {
		SenderContext(
			member: member, lineage: lineage ?? self.lineage, formationDepth: depth)
	}

	/// A book that took frames numbered `numbers` from `sender()`, in that order.
	private func book(taking numbers: [UInt64]) -> StreamBook {
		var book = StreamBook()
		for number in numbers {
			#expect(book.receive(number, from: sender()) != nil)
		}
		return book
	}

	private func stored<T: Codable>(_ value: T) throws -> T {
		try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
	}

	@Test("A view holds the numbers taken, whatever order they came in")
	func holdsNumbersTakenInAnyOrder() throws {
		let orders: [[UInt64]] = [
			[1, 2, 3, 5, 8], [8, 5, 3, 2, 1], [1, 3, 2, 8, 5], [5, 1, 8, 3, 2],
			[2, 8, 1, 5, 3],
		]
		let encoder = JSONEncoder()
		encoder.outputFormatting = .sortedKeys
		var encodings: Set<Data> = []
		for order in orders {
			let book = book(taking: order)
			let view = try #require(book.view(of: 1))
			#expect((0...9).filter(view.contains) == [1, 2, 3, 5, 8])
			#expect(view.highest == 8)
			#expect(view.holeCount == 3)
			encodings.insert(try encoder.encode(book))
		}
		// Neighbours are merged, so the order leaves no trace in what is stored.
		#expect(encodings.count == 1)
	}

	@Test("Two frames with one number are both taken")
	func takesRepeatedNumbers() {
		var book = book(taking: [1, 2])
		#expect(
			book.receive(1, from: sender())
				== StreamBook.Receipt(isHighest: false))
		#expect(
			book.receive(2, from: sender())
				== StreamBook.Receipt(isHighest: false))
		#expect(book.view(of: 1)?.highest == 2)
		#expect(book.view(of: 1)?.holeCount == 0)
	}

	@Test("Only a number above every one held is the highest")
	func tellsTheHighest() {
		var book = StreamBook()
		let numbers: [(UInt64, Bool)] = [
			(3, true), (1, false), (3, false), (4, true), (2, false), (9, true),
		]
		for (number, isHighest) in numbers {
			#expect(book.receive(number, from: sender())?.isHighest == isHighest)
		}
	}

	@Test("The numbers 0 and 2^64 - 1 are taken, and leave the ones between missing")
	func takesExtremeNumbers() throws {
		#expect(book(taking: [0]).view(of: 1)?.holeCount == 0)
		#expect(book(taking: [0, 1]).view(of: 1)?.holeCount == 0)
		for order: [UInt64] in [[0, .max, .max], [.max, 0, .max]] {
			let view = try #require(book(taking: order).view(of: 1))
			#expect(view.highest == .max)
			#expect(view.contains(0))
			#expect(!view.contains(1))
			#expect(!view.contains(.max - 1))
			#expect(view.holeCount == UInt64.max - 1)
		}
		#expect(book(taking: [.max, .max - 1]).view(of: 1)?.holeCount == UInt64.max - 2)
	}

	@Test("Each member's stream has its own view")
	func keepsMembersApart() {
		var book = book(taking: [1, 2])
		#expect(book.view(of: 2)?.ordinal == nil)
		#expect(book.receive(5, from: sender(2, in: otherLineage))?.isHighest == true)
		#expect(book.view(of: 1)?.highest == 2)
		#expect(book.view(of: 2)?.holeCount == 4)

		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 1)
		#expect(book.view(of: 1)?.highest == nil)
		#expect(book.view(of: 2)?.highest == 5)
	}

	@Test("A stream continues in sessions formed with any descriptor of its lineage")
	func continuesAcrossSuccessions() {
		var book = StreamBook()
		for (number, depth): (UInt64, UInt64) in [(1, 0), (2, 3), (3, 1)] {
			#expect(book.receive(number, from: sender(depth: depth)) != nil)
		}
		#expect(book.view(of: 1)?.ordinal == 0)
		#expect(book.view(of: 1)?.highest == 3)
		#expect(book.view(of: 1)?.holeCount == 0)
	}

	@Test(
		"After a change of lineage, every session of the new lineage is taken, and none of the old"
	)
	func startsTheNewLineagesStream() {
		var book = book(taking: [1])
		_ = book.restartStream(of: 1, from: lineage, to: otherLineage, atDepth: 2)
		#expect(book.view(of: 1)?.lineage == otherLineage)
		for depth: UInt64 in 0...3 {
			#expect(book.receive(depth + 1, from: sender(depth: depth)) == nil)
			#expect(
				book.receive(
					depth + 1, from: sender(in: otherLineage, depth: depth))
					!= nil)
		}
	}

	@Test("A frame outside the view changes nothing in it")
	func leavesTheViewAloneWhenRefusing() {
		var book = StreamBook()
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4)
		#expect(book.receive(6, from: sender(depth: 3)) == nil)
		#expect(book.view(of: 1)?.highest == nil)

		for number: UInt64 in [5, 7] {
			#expect(book.receive(number, from: sender(depth: 4)) != nil)
		}
		for number: UInt64 in [6, 100] {
			for refused in [sender(depth: 3), sender(in: otherLineage, depth: 4)] {
				#expect(book.receive(number, from: refused) == nil)
				#expect(book.view(of: 1)?.lineage == lineage)
				#expect(book.view(of: 1)?.highest == 7)
				#expect(book.view(of: 1)?.contains(number) == false)
				#expect(book.view(of: 1)?.holeCount == 1)
			}
		}
	}

	@Test(
		"A view reopened in the same lineage is empty, and takes frames from any number on"
	)
	func reopensEmpty() {
		var book = book(taking: [1, 2, 3])
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4)
		#expect(book.view(of: 1)?.lineage == lineage)
		#expect(book.view(of: 1)?.highest == nil)
		#expect(book.view(of: 1)?.holeCount == 0)

		#expect(book.receive(57, from: sender(depth: 4))?.isHighest == true)
		#expect(book.view(of: 1)?.contains(3) == false)
		#expect(book.view(of: 1)?.holeCount == 0)
	}

	@Test(
		"A reopened view refuses sessions formed before the new descriptor, and takes later ones"
	)
	func reopenedViewRefusesOldSessions() {
		var book = book(taking: [1])
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4)
		let sessions: [(UInt64, Bool)] = [(0, false), (3, false), (4, true), (5, true)]
		for (depth, isTaken) in sessions {
			#expect((book.receive(2, from: sender(depth: depth)) != nil) == isTaken)
		}
	}

	@Test("A reopened view takes a late frame numbered below its first")
	func reopenedViewTakesLateFrames() {
		var book = book(taking: [1])
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4)
		#expect(book.receive(57, from: sender(depth: 4)) != nil)
		#expect(book.receive(55, from: sender(depth: 4))?.isHighest == false)
		#expect(book.view(of: 1)?.contains(55) == true)
		#expect(book.view(of: 1)?.holeCount == 1)
	}

	@Test("A change accepted before any frame came still refuses the old sessions")
	func refusesOldSessionsThatNeverSent() {
		var reopened = StreamBook()
		#expect(
			reopened.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4) == 0)
		#expect(reopened.view(of: 1)?.ordinal == 1)
		#expect(reopened.receive(1, from: sender(depth: 3)) == nil)
		#expect(reopened.receive(1, from: sender(depth: 4)) != nil)

		var replaced = StreamBook()
		#expect(
			replaced.restartStream(of: 1, from: lineage, to: otherLineage, atDepth: 0)
				== 0)
		#expect(replaced.receive(1, from: sender()) == nil)
		#expect(replaced.receive(1, from: sender(in: otherLineage)) != nil)
	}

	@Test(
		"Closing a stream counts its holes from 1, or in a reopened view from its first frame"
	)
	func countsHolesOfClosedViews() {
		var book = book(taking: [2, 5, 5000])
		// 1, 3, 4 and 6 to 4999, more than an acknowledgement's window.
		#expect(
			book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 1) == 4997)

		for number: UInt64 in [12, 10] {
			#expect(book.receive(number, from: sender(depth: 1)) != nil)
		}
		#expect(
			book.restartStream(of: 1, from: lineage, to: otherLineage, atDepth: 0) == 1)

		#expect(book.receive(3, from: sender(in: otherLineage)) != nil)
		#expect(
			book.restartStream(of: 1, from: otherLineage, to: otherLineage, atDepth: 1)
				== 2)
		#expect(
			book.restartStream(of: 1, from: otherLineage, to: otherLineage, atDepth: 2)
				== 0)
	}

	@Test("Each view of a member's stream is ordered after the one it replaces")
	func ordersViews() {
		var book = book(taking: [1])
		#expect(book.view(of: 1)?.ordinal == 0)
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 1)
		#expect(book.receive(1, from: sender(depth: 1)) != nil)
		#expect(book.view(of: 1)?.ordinal == 1)
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 2)
		_ = book.restartStream(of: 1, from: lineage, to: otherLineage, atDepth: 0)
		#expect(book.receive(1, from: sender(in: otherLineage)) != nil)
		#expect(book.view(of: 1)?.ordinal == 3)
	}

	@Test("A frame ranks in the same view whether it came before or after its view was closed")
	func ranksLateFramesInTheirView() {
		var early = book(taking: [11])
		#expect(early.receive(12, from: sender(depth: 3)) != nil)
		#expect(early.viewOrdinal(for: sender(depth: 3)) == 0)

		for (newLineage, depth): (LineageID, UInt64) in [(lineage, 4), (otherLineage, 0)] {
			var late = book(taking: [11])
			_ = late.restartStream(of: 1, from: lineage, to: newLineage, atDepth: depth)
			#expect(late.receive(12, from: sender(depth: 3)) == nil)
			#expect(late.viewOrdinal(for: sender(depth: 3)) == 0)

			let current = sender(in: newLineage, depth: depth)
			#expect(late.viewOrdinal(for: current) == 1)
			#expect(late.receive(12, from: current) != nil)
			#expect(late.viewOrdinal(for: current) == 1)
			#expect(late.viewOrdinal(for: sender(depth: 3)) == 0)
		}
	}

	@Test("After two reopenings in one lineage, a late frame ranks by its session's descriptor")
	func ranksLateFramesAcrossReopenings() {
		var book = book(taking: [1])
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4)
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 7)
		let ranks: [(UInt64, UInt64)] = [
			(0, 0), (3, 0), (4, 1), (5, 1), (6, 1), (7, 2), (8, 2),
		]
		for (depth, ordinal) in ranks {
			#expect(book.viewOrdinal(for: sender(depth: depth)) == ordinal)
			#expect(
				(book.receive(2, from: sender(depth: depth)) != nil)
					== (ordinal == 2))
		}

		_ = book.restartStream(of: 1, from: lineage, to: otherLineage, atDepth: 0)
		for (depth, ordinal) in ranks {
			#expect(book.viewOrdinal(for: sender(depth: depth)) == ordinal)
			#expect(book.viewOrdinal(for: sender(in: otherLineage, depth: depth)) == 3)
		}
	}

	@Test("A change accepted before any frame came still ranks the old stream's late frames")
	func ranksLateFramesOfStreamsThatNeverSent() {
		for (newLineage, depth): (LineageID, UInt64) in [(lineage, 4), (otherLineage, 0)] {
			var book = StreamBook()
			_ = book.restartStream(of: 1, from: lineage, to: newLineage, atDepth: depth)
			#expect(book.receive(1, from: sender(depth: 3)) == nil)
			#expect(book.viewOrdinal(for: sender(depth: 3)) == 0)
			let current = sender(in: newLineage, depth: depth)
			#expect(book.receive(1, from: current) != nil)
			#expect(book.viewOrdinal(for: current) == 1)
		}
	}

	@Test("A stored closed view keeps its rank and none of the numbers it took")
	func forgetsNumbersOfClosedViews() throws {
		let encoder = JSONEncoder()
		encoder.outputFormatting = .sortedKeys
		var open: Set<Data> = []
		var closed: Set<Data> = []
		for numbers: [UInt64] in [[], [1], [2, 5, 9], [.max]] {
			var book = book(taking: numbers)
			_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4)
			for number in numbers {
				#expect(book.receive(number, from: sender(depth: 4)) != nil)
			}
			open.insert(try encoder.encode(book))
			_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 7)
			closed.insert(try encoder.encode(book))

			book = try stored(book)
			let ranks: [(UInt64, UInt64)] = [(3, 0), (4, 1), (6, 1), (7, 2)]
			for (depth, ordinal) in ranks {
				#expect(book.viewOrdinal(for: sender(depth: depth)) == ordinal)
			}
		}
		#expect(open.count == 4)
		#expect(closed.count == 1)
	}

	@Test(
		"A sender has no view before its first frame, nor in a lineage that was never accepted"
	)
	func givesNoViewToUnknownLineages() {
		#expect(StreamBook().viewOrdinal(for: sender()) == nil)

		var book = book(taking: [1])
		#expect(book.viewOrdinal(for: sender()) == 0)
		#expect(book.viewOrdinal(for: sender(2)) == nil)
		#expect(book.receive(2, from: sender(in: otherLineage)) == nil)
		#expect(book.viewOrdinal(for: sender(in: otherLineage)) == nil)

		_ = book.restartStream(of: 1, from: lineage, to: otherLineage, atDepth: 0)
		#expect(book.viewOrdinal(for: sender(in: otherLineage)) == 1)
		#expect(book.viewOrdinal(for: sender(in: CommProtocolTests.lineage(3))) == nil)
		#expect(book.viewOrdinal(for: sender(2, in: otherLineage)) == nil)
	}

	@Test(
		"A stored book goes on where it was, with a reopened view still refusing old sessions"
	)
	func survivesStorage() throws {
		var book = book(taking: [1])
		_ = book.restartStream(of: 1, from: lineage, to: lineage, atDepth: 4)
		for number: UInt64 in [5, 7] {
			#expect(book.receive(number, from: sender(depth: 4)) != nil)
		}
		#expect(book.receive(.max, from: sender(2)) != nil)

		book = try stored(book)
		#expect(book.receive(6, from: sender(depth: 3)) == nil)
		#expect(book.view(of: 1)?.holeCount == 1)
		#expect(
			book.receive(6, from: sender(depth: 4))
				== StreamBook.Receipt(isHighest: false))
		#expect(book.view(of: 1)?.highest == 7)
		#expect(book.view(of: 1)?.holeCount == 0)
		#expect(book.view(of: 2)?.highest == .max)
	}
}
