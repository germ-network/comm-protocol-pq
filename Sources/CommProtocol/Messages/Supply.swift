import Foundation

/// The grants one sender hands one member, on the wire grouped by host and then by expiry.
public struct Supply: Hashable, Sendable {
	public let grants: [Grant]

	public init(_ grants: [Grant]) {
		self.grants = grants
	}
}

extension Supply: Codable {
	/// Reads every grant it can: "A receiver skips a group it cannot decode and keeps the
	/// rest." A group is a host's, or one expiry's within it.
	public init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}

	/// Groups hosts and expiries in order of first appearance. Throws if there are no grants,
	/// which the wire format cannot express.
	public func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
