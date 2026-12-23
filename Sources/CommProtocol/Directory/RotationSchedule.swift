import Foundation

/// When an owner replaces its KeyPackage or its identity key if nothing calls for it.
public enum RotationSchedule {
	/// Returns when to replace a KeyPackage or an identity key next, if nothing calls for it sooner.
	///
	/// The wait beyond `minimumWait` is exponentially distributed: however long ago the last rotation
	/// was, the next is as likely as ever. So when one comes doesn't tell whether an event called for
	/// it, except within `minimumWait`.
	///
	/// Draw a date once after each rotation, whatever its cause, and store it. If it has passed,
	/// rotate now.
	///
	/// - Parameters:
	///   - last: When this was last replaced.
	///   - minimumWait: The least time between two routine rotations, in seconds.
	///   - meanExtraWait: How much longer the wait is on average, in seconds. Not negative.
	///   - source: A cryptographically secure random source.
	public static func nextRotation(
		after last: Date, minimumWait: TimeInterval, meanExtraWait: TimeInterval,
		using source: inout some RandomNumberGenerator
	) -> Date {
		let share = Double.random(in: 0..<1, using: &source)
		return last + minimumWait - meanExtraWait * log(1 - share)
	}
}
