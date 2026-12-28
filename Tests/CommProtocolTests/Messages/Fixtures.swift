import CommProtocol
import Foundation

let day: TimeInterval = 86_400

/// A 00:00 UTC.
let midnight = Date(timeIntervalSince1970: 20_000 * day)

let aliceDID = DID("did:plc:alice")!
let bobDID = DID("did:plc:bob")!

extension MailboxKey {
	/// A key told apart from others by `number`.
	init(number: UInt8) {
		self.init(Data(repeating: number, count: 32))!
	}
}

/// Grants for the keys numbered `numbers`, as minted at `date`.
func grants(
	_ numbers: ClosedRange<UInt8>, host: String = "a", mintedAt date: Date = midnight
) -> [Grant] {
	numbers.map {
		Grant(key: MailboxKey(number: $0), host: host, expiry: Grant.expiry(mintedAt: date))
	}
}
