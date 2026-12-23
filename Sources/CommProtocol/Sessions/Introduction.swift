/// What the founder of a session tells the recipient in the Welcome, so that the recipient can
/// reach the founder before any other message.
///
/// Read `grants` with `GrantBook.receive(grants:from:)`, which takes this member's own entry only,
/// and `standingGrant` with `GrantBook.receive(introducedStandingGrant:from:)`.
struct Introduction: Hashable, Sendable {
	/// Grants for reaching the founder, by member index, each supply for one member alone.
	///
	/// In an introduction that was received, a supply may have no grants, since a receiver "skips
	/// a group it cannot decode" (spec section 10.1). Such an introduction can't be encoded.
	let grants: [UInt64: Supply]
	/// The founder's standing grant in the cohort.
	let standingGrant: MailboxKey

	/// Creates the introduction of a session to found, or returns `nil` if `grants` or a supply in
	/// it is empty, which the wire format can't express.
	init?(grants: [UInt64: Supply], standingGrant: MailboxKey) {
		guard !grants.isEmpty, grants.values.allSatisfy({ !$0.grants.isEmpty }) else {
			return nil
		}
		self.grants = grants
		self.standingGrant = standingGrant
	}
}

/// Read it with `StrictCBOR.decode`, which ignores unknown keys. A Welcome whose introduction fails
/// to decode is disposed of.
extension Introduction: Codable {
	enum CodingKeys: Int, CodingKey {
		// 1 is reserved for links.
		case grants = 2
		case standingGrant = 3
	}

	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		grants = try container.decodeMemberMap(Supply.self, forKey: .grants)
		standingGrant = try container.decode(MailboxKey.self, forKey: .standingGrant)
		guard !grants.isEmpty else {
			throw DecodingError.dataCorruptedError(
				forKey: .grants, in: container,
				debugDescription: "An introduction has grants.")
		}
	}
}
