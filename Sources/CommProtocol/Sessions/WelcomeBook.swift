import Foundation

/// Decides on the Welcomes a member receives, and remembers which it has decided on.
///
/// "The last-resort KeyPackage is used by every initiator, so a captured Welcome to it can be
/// sent again" (spec section 8). Store the book together with the session that a call returns, in
/// one step: with an earlier book, the Welcome could be accepted twice.
struct WelcomeBook: Codable, Sendable {
	/// The `group_id` of each Welcome accepted or disposed of.
	///
	/// Each commits to the KeyPackage the Welcome was sealed to. They are never dropped, though
	/// they may be with the KeyPackage's private keys: a Welcome that is held can be joined
	/// without those.
	private var decided: Set<Data> = []

	/// Creates a book that has seen no Welcome.
	init() {}

	/// Opens a Welcome, or returns `nil` if it can't be opened, repeats one that was decided on,
	/// isn't admitted, or has an introduction that doesn't parse. The book records the last two
	/// as disposed of.
	///
	/// Read the record that holds `initiatorKeyPackage` at once, and keep it with the Welcome:
	/// key monitors serve a replaced one only for a while.
	///
	/// Hold no second Welcome with the `groupID` of one that is held already: the book doesn't
	/// know those that wait.
	///
	/// - Parameters:
	///   - isAdmitted: Whether this member's current contact policy admits the DID whose DID
	///     mailbox the Welcome came through. A standing grant, or a grant of the predecessor
	///     protocol, admits it whatever the policy. Another grant is no way in for a Welcome, and
	///     admits none.
	mutating func open(
		_ welcome: Data, isAdmitted: Bool, by scheme: some SessionScheme
	) -> InspectedWelcome? {
		guard let inspected = scheme.inspect(welcome),
			!decided.contains(inspected.groupID)
		else { return nil }
		guard isAdmitted, inspected.parsedIntroduction != nil else {
			dispose(of: inspected)
			return nil
		}
		return inspected
	}

	/// Accepts a Welcome if everything it depends on holds now.
	///
	/// Read the initiator's key record again for this call: its identity key may have changed
	/// since the Welcome was opened. Store the pin of that reading first.
	///
	/// - Parameters:
	///   - isAdmitted: As in `open`, with the contact policy as it is now.
	///   - records: The initiator's KeyPackage records, current and replaced, as
	///     `ReplacedKeyPackageReading` takes them.
	///   - keyReading: What the initiator's key record says now, or `nil` if none was usable. It
	///     must be of the DID that `isAdmitted` is about.
	///   - own: This member's descriptors in its current lineage. A Welcome to a KeyPackage that
	///     names another is refused: its seat could never take up the current descriptor.
	mutating func accept<Scheme: SessionScheme>(
		_ welcome: InspectedWelcome, isAdmitted: Bool,
		from records: [ReplacedKeyPackageRecord], under keyReading: KeyRecordReading?,
		as own: [IdentityDescriptor], by scheme: Scheme
	) -> WelcomeDecision<Scheme.Group> {
		guard !decided.contains(welcome.groupID), isAdmitted,
			let introduction = welcome.parsedIntroduction
		else {
			dispose(of: welcome)
			return .refused
		}
		let reading = ReplacedKeyPackageReading(
			of: welcome.initiatorKeyPackage, from: records, under: keyReading,
			validatedBy: scheme)
		if case .unresolvable = reading { return .held }

		decided.insert(welcome.groupID)
		guard case .usable(let keyPackage) = reading,
			let group = scheme.join(welcome, from: keyPackage.record.record),
			case .valid(let ownSeat) = Seat.checkEntry(
				of: group.ownLeaf, beside: nil,
				resolving: { reference in own.first { $0.reference == reference } }),
			let session = OneToOneSession(
				group, ownSeat: ownSeat, peerDescriptor: keyPackage.descriptor)
		else { return .refused }
		return .accepted(session, introduction)
	}

	/// Records that this member won't accept a Welcome, because the user declined it or it was
	/// held for an absence horizon.
	mutating func dispose(of welcome: InspectedWelcome) {
		decided.insert(welcome.groupID)
	}
}

/// What became of a Welcome that a member tried to accept.
enum WelcomeDecision<Group: SessionGroup>: Sendable {
	/// This member is in the session, which becomes its active one.
	///
	/// If the initiator's identity key changed discontinuously and this session is the first news
	/// of it, make the calls that `StreamBook.restartStream` lists before taking the
	/// introduction's grants: `GrantBook` would ignore a new lineage's standing grant for the old
	/// one's.
	case accepted(OneToOneSession<Group>, Introduction)
	/// It never can be accepted. The book has recorded it, so discard it.
	case refused
	/// That can't be told yet. Hold the Welcome with `records`, read the initiator's records again
	/// and retry, for no longer than an absence horizon from its receipt. Then dispose of it (spec
	/// section 14.11).
	case held
}

extension InspectedWelcome {
	/// The introduction, or `nil` if it doesn't parse.
	fileprivate var parsedIntroduction: Introduction? {
		try? StrictCBOR.decode(Introduction.self, from: introduction)
	}
}
