import Foundation

/// The grants one sender hands one member, on the wire grouped by host and then by expiry.
public struct Supply: Hashable, Sendable {
	/// The grants, in the order they are handed over.
	public let grants: [Grant]

	/// Creates a supply of `grants`.
	public init(_ grants: [Grant]) {
		self.grants = grants
	}
}

extension Supply: Codable {
	/// Reads every grant it can: a receiver "skips a group it cannot decode, whether a host's or
	/// an expiry's, and keeps the rest" (spec section 10.1). If all are skipped, the result has
	/// no grants and cannot be encoded.
	public init(from decoder: any Decoder) throws {
		let groups = try decoder.singleValueContainer().decode([Skippable<HostGroup>].self)
		guard !groups.isEmpty else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "A supply holds at least one group."))
		}
		grants = groups.compactMap(\.value).flatMap { group in
			group.expiries.flatMap { expiry in
				expiry.keys.map {
					Grant(key: $0, host: group.host, expiry: expiry.expiry)
				}
			}
		}
	}

	/// Groups hosts and expiries in order of first appearance. Throws if there are no grants,
	/// which the wire format cannot express.
	public func encode(to encoder: any Encoder) throws {
		var groups: [HostGroup] = []
		for grant in grants {
			let host = groups.firstIndex { $0.host == grant.host } ?? groups.endIndex
			if host == groups.endIndex {
				groups.append(HostGroup(host: grant.host))
			}
			let expiries = groups[host].expiries
			let expiry =
				expiries.firstIndex { $0.expiry == grant.expiry }
				?? expiries.endIndex
			if expiry == expiries.endIndex {
				groups[host].expiries.append(ExpiryGroup(expiry: grant.expiry))
			}
			groups[host].expiries[expiry].keys.append(grant.key)
		}
		guard !groups.isEmpty else {
			throw EncodingError.invalidValue(
				self,
				.init(
					codingPath: encoder.codingPath,
					debugDescription: "A supply holds at least one grant."))
		}
		var container = encoder.singleValueContainer()
		try container.encode(groups)
	}

	private struct HostGroup: Codable {
		let host: String
		var expiries: [ExpiryGroup] = []

		init(host: String) {
			self.host = host
		}

		init(from decoder: any Decoder) throws {
			var container = try decoder.arrayContainer(count: 2)
			host = try container.decode(String.self)
			expiries = try container.decode([Skippable<ExpiryGroup>].self).compactMap(
				\.value)
		}

		func encode(to encoder: any Encoder) throws {
			var container = encoder.unkeyedContainer()
			try container.encode(host)
			try container.encode(expiries)
		}
	}

	private struct ExpiryGroup: Codable {
		let expiry: UInt64
		var keys: [MailboxKey] = []

		init(expiry: UInt64) {
			self.expiry = expiry
		}

		init(from decoder: any Decoder) throws {
			var container = try decoder.arrayContainer(count: 2)
			expiry = try container.decode(UInt64.self)
			keys = try container.decode([MailboxKey].self)
		}

		func encode(to encoder: any Encoder) throws {
			var container = encoder.unkeyedContainer()
			try container.encode(expiry)
			try container.encode(keys)
		}
	}

	/// An element that may fail to decode without failing the array it is in.
	private struct Skippable<Value: Decodable>: Decodable {
		let value: Value?

		init(from decoder: any Decoder) {
			value = try? Value(from: decoder)
		}
	}
}
