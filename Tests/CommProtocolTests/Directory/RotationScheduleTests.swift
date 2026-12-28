import Foundation
import Testing

@testable import CommProtocol

struct RotationScheduleTests {
	@Test(
		"No rotation comes before the least wait, and the wait beyond it is exponentially distributed"
	)
	func drawsMemorylessWaits() throws {
		var source = SeededGenerator(seed: 19)
		let waits = (1...20_000).map { _ in
			RotationSchedule.nextRotation(
				after: midnight, minimumWait: 7 * day, meanExtraWait: 30 * day,
				using: &source
			).timeIntervalSince(midnight) - 7 * day
		}
		#expect(waits.allSatisfy { $0 >= 0 })
		let count = Double(waits.count)
		#expect(abs(waits.reduce(0, +) / count - 30 * day) < day)
		// However long the wait has been, the same share goes on for another mean.
		for means in 1...3 {
			let share = Double(waits.count { $0 > Double(means) * 30 * day }) / count
			#expect(abs(share - exp(-Double(means))) < 0.01)
		}

		let next = RotationSchedule.nextRotation(
			after: midnight, minimumWait: 7 * day, meanExtraWait: 0, using: &source)
		#expect(next == midnight + 7 * day)

		/// Draws the lowest number each time.
		struct LowestGenerator: RandomNumberGenerator {
			func next() -> UInt64 { 0 }
		}
		var lowest = LowestGenerator()
		#expect(
			RotationSchedule.nextRotation(
				after: midnight, minimumWait: 7 * day, meanExtraWait: 30 * day,
				using: &lowest) == midnight + 7 * day)
	}

	@Test(
		"The keys of a replaced KeyPackage are deleted 91 days after the replacement at the latest"
	)
	func datesKeyDeletion() throws {
		#expect(
			Retention.keyDeletionDeadline(forKeyPackageReplacedAt: midnight)
				== midnight + 91 * day)
	}
}
