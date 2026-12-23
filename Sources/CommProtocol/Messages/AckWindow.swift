import Foundation

extension Ack {
	/// How many frames below `high` a bitmap of the greatest length can mark.
	private static let windowSize: UInt64 = 1024

	/// Creates the acknowledgement of everything `view` holds, or returns `nil` if it holds nothing.
	///
	/// In a view reopened in the middle of a stream, it marks the frames that only an earlier view
	/// took: this member "confirms nothing it took only under the earlier descriptor".
	init?(view: StreamView) {
		fatalError("unimplemented")
	}

	/// The frames it tells of: `high`, and those a bitmap can mark. It says nothing of any other.
	var window: ClosedRange<UInt64> {
		fatalError("unimplemented")
	}

	/// Returns whether it marks the frame numbered `seq` as missing.
	///
	/// A byte that the bitmap leaves out marks nothing, so trailing zero bytes make no difference.
	func marksMissing(_ seq: UInt64) -> Bool {
		fatalError("unimplemented")
	}
}
