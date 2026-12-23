import CommProtocol
import Foundation

let day: TimeInterval = 86_400

/// A 00:00 UTC.
let midnight = Date(timeIntervalSince1970: 20_000 * day)

extension MailboxKey {
	/// A key told apart from others by `number`.
	init(number: UInt8) {
		self.init(Data(repeating: number, count: 32))!
	}
}
