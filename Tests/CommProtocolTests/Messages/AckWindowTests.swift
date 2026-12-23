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
		let bitmap: String?
		let encoded: String
	}

	@Test(
		"A view is acknowledged with the bytes in the vectors, which read back as what it holds"
	)
	func matchesVectors() throws {
		Issue.record("unimplemented")
	}

	@Test("A view that holds nothing has no acknowledgement, new or reopened")
	func acknowledgesNothingBeforeTheFirstFrame() {
		Issue.record("unimplemented")
	}

	@Test(
		"Exactly the numbers from 1 that the view lacks, up to 1024 below the highest, are marked"
	)
	func marksWhatTheViewLacks() {
		Issue.record("unimplemented")
	}

	@Test(
		"A reopened view marks what an earlier one took, and a late frame only until it is taken"
	)
	func marksFramesOfTheEarlierView() {
		Issue.record("unimplemented")
	}

	@Test("Trailing zero bytes in a bitmap change nothing")
	func readsUntrimmedBitmaps() {
		Issue.record("unimplemented")
	}

	@Test("A highest number of 0, 1 or 2^64 - 1 is acknowledged, with a window that stops at 0")
	func staysInRange() {
		Issue.record("unimplemented")
	}
}
