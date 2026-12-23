import Foundation

extension Ack {
	/// How many frames below `high` a bitmap of the greatest length can mark.
	private static let windowSize: UInt64 = 1024

	/// Creates the acknowledgement of everything `view` holds, or returns `nil` if it holds nothing.
	///
	/// In a view reopened in the middle of a stream, it marks the frames that only an earlier view
	/// took: this member "confirms nothing it took only under the earlier descriptor".
	init?(view: StreamView) {
		guard let high = view.highest else { return nil }
		var bitmap = Data()
		// Numbering starts at 1, so 0 is never missing.
		let count = min(max(high, 1) - 1, Self.windowSize)
		for bit in 0..<count where !view.contains(high - 1 - bit) {
			let index = Int(bit / 8)
			// Adding only the bytes up to one that marks a frame leaves no zeros to trim.
			bitmap.append(Data(count: max(0, index + 1 - bitmap.count)))
			bitmap[index] |= Self.mask(bit)
		}
		self.init(high: high, bitmap: bitmap.isEmpty ? nil : bitmap)
	}

	/// The frames it tells of: `high`, and those a bitmap can mark. It says nothing of any other.
	var window: ClosedRange<UInt64> {
		(high - min(high, Self.windowSize))...high
	}

	/// Returns whether it marks the frame numbered `seq` as missing.
	///
	/// A byte that the bitmap leaves out marks nothing, so trailing zero bytes make no difference.
	func marksMissing(_ seq: UInt64) -> Bool {
		guard let bitmap, seq < high else { return false }
		let bit = high - 1 - seq
		guard bit / 8 < bitmap.count else { return false }
		return bitmap[Int(bit / 8)] & Self.mask(bit) != 0
	}

	/// "Bit `i` of the bitmap is bit `i mod 8` of byte `i div 8`, counting from the most
	/// significant bit."
	private static func mask(_ bit: UInt64) -> UInt8 {
		0x80 >> UInt8(bit % 8)
	}
}
