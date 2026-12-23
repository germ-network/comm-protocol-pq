import Foundation

/// The 32-byte secret that admits deliveries to one mailbox: a grant's key, or a whole
/// standing grant.
public struct MailboxKey: Hashable, Sendable {
	/// The secret itself, 32 bytes.
	public let bytes: Data

	/// Creates a key from `bytes`, or returns `nil` unless there are 32 of them.
	public init?(_ bytes: Data) {
		guard bytes.count == 32 else { return nil }
		self.bytes = Data(bytes)
	}
}

extension MailboxKey: Codable {
	public init(from decoder: any Decoder) throws {
		guard let key = Self(try decoder.byteString()) else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "A mailbox key is 32 bytes."))
		}
		self = key
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.singleValueContainer()
		try container.encode(bytes)
	}
}
