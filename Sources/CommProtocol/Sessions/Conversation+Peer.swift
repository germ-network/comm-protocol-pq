import Foundation

extension Conversation {
	// MARK: Reading the peer's records

	/// Compares the peer's records with the pin, stores the new pin with all that follows from it,
	/// and tries again what is held.
	///
	/// If the peer's identity key changed discontinuously, this accepts the change: nothing is sent
	/// in the sessions with the old key any more, `keyChangeNotice` is set, and `needsSession` is
	/// true.
	///
	/// Call it when `stalledSince` or a pending Welcome asks for it, when the user opens the
	/// conversation, and in any case before `startSession` if the last reading was `unendorsed` or
	/// `stale`.
	///
	/// - Parameter unproven: An earlier reading whose key to accept, if the records still say the same:
	///   one that was `unendorsed`, after a short wait of the application's choosing, or `stale`,
	///   once the user was told that the record looks old. It then counts as a discontinuous change,
	///   and is returned as one. Any other reading is ignored.
	/// - Returns: What the key records said, or `nil` if none was usable. Then, or if it is
	///   `unendorsed` or `stale`, no session can be founded, and the existing ones are to be shown
	///   as unverified. The pins in it are stored already.
	@discardableResult
	public mutating func refresh(
		with records: PeerRecords, by scheme: some SessionScheme<Group>, now: Date,
		accepting unproven: KeyRecordReading? = nil
	) -> KeyRecordReading? {
		fatalError("unimplemented")
	}

	// MARK: Forming sessions

	/// Whether this member can't send before it starts a session, or accepts one.
	public var needsSession: Bool {
		fatalError("unimplemented")
	}

	/// Founds a session with the peer's current KeyPackage, which becomes the active one, and adds
	/// its Welcome to `deliveries`.
	///
	/// It can be called at any time. A new session "is always a way out of an old one" (spec
	/// section 8.5).
	///
	/// - Parameters:
	///   - records: The peer's records, read for this call. They are used as in `refresh`.
	///   - own: This member's current KeyPackage, read through its own key monitors.
	///   - pool: Gives the peer grants. Store it no later than the conversation.
	/// - Throws: `ConversationError`, or an error of the scheme.
	public mutating func startSession(
		with records: PeerRecords, from own: CurrentKeyPackage,
		drawingOn pool: inout GrantPool, by scheme: some SessionScheme<Group>, now: Date
	) throws {
		fatalError("unimplemented")
	}

	/// Accepts a pending Welcome if everything it depends on holds now. Its session becomes the
	/// active one.
	///
	/// - Parameters:
	///   - isAdmitted: Whether this member's contact policy admits the peer now. It doesn't matter
	///     for a Welcome that came through a standing grant or a predecessor's grant.
	///   - records: The peer's records, read for this call. They are used as in `refresh`.
	///   - own: This member's descriptors. Those of another lineage than the current one are ignored.
	/// - Returns: Whether this member is in the session. If not, the Welcome is gone from
	///   `welcomes` if it never can be accepted, and otherwise still waits there for a record.
	@discardableResult
	public mutating func accept(
		_ id: PendingWelcome.ID, isAdmitted: Bool, with records: PeerRecords,
		as own: [IdentityDescriptor], by scheme: some SessionScheme<Group>, now: Date
	) -> Bool {
		fatalError("unimplemented")
	}

	/// Disposes of a pending Welcome that the user doesn't want.
	public mutating func decline(_ id: PendingWelcome.ID) {
		fatalError("unimplemented")
	}

	// MARK: This member's lineage

	/// Goes on under a new lineage of this member, to which nothing leads from the one before.
	///
	/// Its messages are numbered from 1 again, and it can't send before a new session is formed. It
	/// still receives in the old sessions, until the peer reads the new key.
	///
	/// Does nothing if `own` is another member's descriptor, or of the lineage in use.
	///
	/// - Parameter standingGrant: One taken from the pool, which replaces the current one.
	public mutating func startLineage(
		as own: IdentityDescriptor, standingGrant: MailboxKey, now: Date
	) {
		fatalError("unimplemented")
	}
}
