import Foundation

/// What the founder of a session tells the recipient in the Welcome, so that the recipient can
/// reach the founder before any other message.
///
/// Read `grants` with `GrantBook.receive(grants:from:)`, which takes this member's own entry only,
/// and `standingGrant` with `GrantBook.receive(introducedStandingGrant:from:)`.
struct Introduction: Hashable, Sendable {
	/// Grants for reaching the founder, by member index, each supply for one member alone. If it is
	/// empty, a recipient that holds none uses `standingGrant`.
	///
	/// In an introduction that was received, a supply may have no grants, since a receiver "skips
	/// a group it cannot decode" (spec section 10.1). Such an introduction can't be encoded.
	let grants: [UInt64: Supply]
	/// The founder's standing grant in the cohort.
	let standingGrant: MailboxKey
	/// The encoded envelope of the first frame that the founder sends in the session, or `nil` if
	/// the Welcome brings none. Take it like any other frame of the session, once that is accepted.
	///
	/// It may not parse, which does not make the introduction invalid.
	let firstFrame: Data?

	/// Creates the introduction of a session to found.
	init(
		grants: [UInt64: Supply] = [:], standingGrant: MailboxKey, firstFrame: Data? = nil
	) {
		self.grants = grants
		self.standingGrant = standingGrant
		self.firstFrame = firstFrame
	}
}

/// Read it with `StrictCBOR.decode`, which ignores unknown keys. A Welcome whose introduction fails
/// to decode is disposed of.
extension Introduction: Codable {
	enum CodingKeys: Int, CodingKey {
		// 1 is reserved for links.
		case grants = 2
		case standingGrant = 3
		case firstFrame = 4
	}

	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		grants = try container.decodeMemberMap(Supply.self, forKey: .grants)
		standingGrant = try container.decode(MailboxKey.self, forKey: .standingGrant)
		firstFrame =
			container.contains(.firstFrame)
			? try container.superDecoder(forKey: .firstFrame).byteString() : nil
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		if !grants.isEmpty {
			try container.encode(grants, forKey: .grants)
		}
		try container.encode(standingGrant, forKey: .standingGrant)
		try container.encodeIfPresent(firstFrame, forKey: .firstFrame)
	}
}
