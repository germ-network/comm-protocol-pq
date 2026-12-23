import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct AckWindowTests {
	private struct Vector: Decodable {
		let name: String
		/// The numbers the view holds, as inclusive ranges.
		let taken: [[UInt64]]
		let high: UInt64
		let bitmap: HexData?
		let encoded: HexData
	}

	/// A view that took `numbers` in that order.
	private func view(taking numbers: some Sequence<UInt64>) throws -> StreamView {
		var book = StreamBook()
		for number in numbers {
			#expect(book.receive(number, from: SenderContext(number: 1)) != nil)
		}
		return try #require(book.view(of: 1))
	}

	private func ack(in book: StreamBook) throws -> Ack? {
		Ack(view: try #require(book.view(of: 1)))
	}

	@Test(
		"A view is acknowledged with the bytes in the vectors, which read back as what it holds"
	)
	func matchesVectors() throws {
		for vector in try VectorFile.load("ack", as: [Vector].self) {
			let name = Comment(rawValue: vector.name)
			let view = try view(taking: vector.taken.lazy.flatMap { $0[0]...$0[1] })
			let ack = try #require(Ack(view: view), name)
			#expect(ack.high == vector.high, name)
			#expect(ack.bitmap == vector.bitmap?.bytes, name)
			#expect(try StrictCBOR.encode(ack) == vector.encoded.bytes, name)

			let read = try StrictCBOR.decode(Ack.self, from: vector.encoded.bytes)
			#expect(read.window.upperBound == vector.high, name)
			for seq in read.window where seq > 0 {
				#expect(read.marksMissing(seq) == !view.contains(seq), name)
			}
		}
	}

	@Test("A view that holds nothing has no acknowledgement, new or reopened")
	func acknowledgesNothingBeforeTheFirstFrame() throws {
		var book = StreamBook()
		_ = book.restartStream(of: 1, from: lineage(1), to: lineage(2), atDepth: 0)
		#expect(try ack(in: book) == nil)

		#expect(book.receive(1, from: SenderContext(number: 1, lineage: lineage(2))) != nil)
		#expect(try ack(in: book) != nil)
		_ = book.restartStream(of: 1, from: lineage(2), to: lineage(2), atDepth: 1)
		#expect(try ack(in: book) == nil)
	}

	@Test(
		"Exactly the numbers from 1 that the view lacks, up to 1024 below the highest, are marked"
	)
	func marksWhatTheViewLacks() throws {
		var generator = SeededGenerator(seed: 1)
		for round in 0..<60 {
			let high = UInt64.random(in: 1...3000, using: &generator)
			// From a view of only the highest to a full one.
			let share = Double(round % 6) / 5
			let numbers = (1...high).filter {
				$0 == high || Double.random(in: 0..<1, using: &generator) < share
			}
			let view = try view(taking: numbers.shuffled(using: &generator))
			let ack = try #require(Ack(view: view))
			#expect(ack.high == high)
			#expect(ack.bitmap?.last != 0)

			let lowest = high > 1024 ? high - 1024 : 0
			#expect(ack.window == lowest...high)
			let missing = (0...(high + 10)).filter {
				$0 >= max(lowest, 1) && $0 < high && !view.contains($0)
			}
			#expect((0...(high + 10)).filter(ack.marksMissing) == missing)
		}
	}

	@Test(
		"A reopened view marks what an earlier one took, and a late frame only until it is taken"
	)
	func marksFramesOfTheEarlierView() throws {
		let reopened = SenderContext(number: 1, formationDepth: 4)
		var book = StreamBook()
		for number: UInt64 in 1...5 {
			#expect(book.receive(number, from: SenderContext(number: 1)) != nil)
		}
		_ = book.restartStream(of: 1, from: lineage(1), to: lineage(1), atDepth: 4)
		#expect(book.receive(8, from: reopened) != nil)
		var ack = try #require(try self.ack(in: book))
		#expect(ack.high == 8)
		#expect((0...9).filter(ack.marksMissing) == [1, 2, 3, 4, 5, 6, 7])

		#expect(book.receive(6, from: reopened) != nil)
		ack = try #require(try self.ack(in: book))
		#expect((0...9).filter(ack.marksMissing) == [1, 2, 3, 4, 5, 7])
	}

	@Test("Trailing zero bytes in a bitmap change nothing")
	func readsUntrimmedBitmaps() throws {
		let trimmed = try #require(Ack(high: 2000, bitmap: Data([0x40, 0x20])))
		let bytes = Data([0x40, 0x20]) + Data(count: 126)
		for count in 3...128 {
			let ack = try #require(Ack(high: 2000, bitmap: bytes.prefix(count)))
			#expect(ack.window == trimmed.window)
			for seq: UInt64 in 900...2001 {
				#expect(ack.marksMissing(seq) == trimmed.marksMissing(seq))
			}
		}
		let none = try #require(Ack(high: 2000, bitmap: Data(count: 128)))
		#expect(!(900...2001).contains(where: none.marksMissing))
	}

	@Test("A highest number of 0, 1 or 2^64 - 1 is acknowledged, with a window that stops at 0")
	func staysInRange() throws {
		for high: UInt64 in [0, 1] {
			let ack = try #require(Ack(view: view(taking: [high])))
			#expect(ack.high == high)
			#expect(ack.bitmap == nil)
		}
		let highest = try #require(Ack(view: view(taking: [1, .max])))
		#expect(highest.high == .max)
		#expect(highest.bitmap == Data(repeating: 0xff, count: 128))

		let windows: [(UInt64, ClosedRange<UInt64>)] = [
			(0, 0...0), (1, 0...1), (1023, 0...1023), (1024, 0...1024),
			(1025, 1...1025),
			(.max, (.max - 1024)...(.max)),
		]
		for (high, window) in windows {
			let ack = try #require(
				Ack(high: high, bitmap: Data(repeating: 0xff, count: 128)))
			#expect(ack.window == window)
			for seq: UInt64 in [
				0, 1, 1023, 1024, 1025, .max - 1025, .max - 1024, .max - 1, .max,
			] {
				#expect(
					ack.marksMissing(seq)
						== (window.contains(seq) && seq != high))
			}
		}
	}
}
