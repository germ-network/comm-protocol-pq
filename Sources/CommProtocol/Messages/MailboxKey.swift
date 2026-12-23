import Foundation

/// The 32-byte secret that admits deliveries to one mailbox: a grant's key, or a whole
/// standing grant.
public struct MailboxKey: Hashable, Sendable {
	public let bytes: Data

	/// Creates a key from `bytes`, or returns `nil` unless there are 32 of them.
	public init?(_ bytes: Data) {
		fatalError("unimplemented")
	}
}

extension MailboxKey: Codable {
	public init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}

	public func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
