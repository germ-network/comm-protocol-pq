import Foundation

/// Permission to deliver to one mailbox of its issuer.
public struct Grant: Hashable, Sendable {
	/// The secret the holder derives the mailbox's address from and authenticates with.
	public let key: MailboxKey
	/// The relay holding the mailbox.
	public let host: String
	/// Seconds since the Unix epoch.
	public let expiry: UInt64

	/// Creates a grant that was minted at `host` and expires at `expiry`.
	public init(key: MailboxKey, host: String, expiry: UInt64) {
		self.key = key
		self.host = host
		self.expiry = expiry
	}

	/// Returns the expiry every issuer gives a grant minted at `date`: "the first 00:00 UTC
	/// at least 30 days after minting". `date` cannot be before 1970.
	public static func expiry(mintedAt date: Date) -> UInt64 {
		let day: TimeInterval = 86_400
		return UInt64(((date.timeIntervalSince1970 / day).rounded(.up) + 30) * day)
	}

	/// Whether a holder may start a delivery: "A holder MUST NOT start a delivery to a grant
	/// within one day of its expiry."
	func isUsable(at now: Date) -> Bool {
		timeLeft(at: now) > 86_400
	}

	/// Whether the grant, while unspent, counts toward its holder's supply: "more than half
	/// its lifetime remains".
	///
	/// A lifetime is 30 to 31 days, depending on the time of day of minting. This takes the
	/// longest, so a grant stops counting up to 12 hours early.
	func countsTowardSupply(at now: Date) -> Bool {
		timeLeft(at: now) > 15.5 * 86_400
	}

	private func timeLeft(at now: Date) -> TimeInterval {
		TimeInterval(expiry) - now.timeIntervalSince1970
	}
}

extension Grant: Codable {
	enum CodingKeys: Int, CodingKey {
		case key = 1
		case host = 2
		case expiry = 3
	}

	public init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		key = try container.decode(MailboxKey.self, forKey: .key)
		host = try container.decode(String.self, forKey: .host)
		expiry = try container.decode(UInt64.self, forKey: .expiry)
	}
}
