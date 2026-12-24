import Foundation

extension Conversation {
	// MARK: Reading the peer's records

	/// Compares the peer's records with the pin, stores the new pin with all that follows from it,
	/// and tries again what is held.
	///
	/// If the peer's identity key changed discontinuously, this accepts the change: nothing is sent
	/// in the sessions with the old key any more, `keyChangeNotice` is set, and `needsSession(as:)`
	/// is true. Whoever holds the old key still knows this member's standing grant, so replace it with
	/// `grants.replaceStandingGrant(with:now:)`.
	///
	/// Call it when `stalledSince` or a pending Welcome asks for it, when the user opens the
	/// conversation, and in any case before `startSession` if the last reading was `unendorsed` or
	/// `stale`.
	///
	/// - Parameter unproven: An earlier reading whose key to accept, if the records still say the same:
	///   one that was `unendorsed`, after a short wait of the application's choosing, or `stale`,
	///   once the user was told that the record looks old. It then counts as a discontinuous change,
	///   and is returned as one. Any other reading is ignored.
	/// - Returns: What the key records said, or `nil` if none was usable. If it is `nil` or `stale`,
	///   no session can be founded, and the existing ones are to be shown as unverified. If it is
	///   `unendorsed`, none can be founded either, but the existing ones carry on (spec section 6.2).
	///   The pins in it are stored already.
	@discardableResult
	public mutating func refresh(
		with records: PeerRecords, by scheme: some SessionScheme<Group>, now: Date,
		accepting unproven: KeyRecordReading? = nil
	) -> KeyRecordReading? {
		read(records, by: scheme, now: now, accepting: unproven).reading
	}

	/// Does what `refresh` says. Also returns the KeyPackage to start a session with, if the
	/// records have one.
	private mutating func read(
		_ records: PeerRecords, by scheme: some SessionScheme<Group>, now: Date,
		accepting unproven: KeyRecordReading? = nil
	) -> (reading: KeyRecordReading?, keyPackage: CurrentKeyPackage?) {
		discardExpired(now: now)
		var reading = KeyRecordReading(
			of: peer, from: records.keys, comparedWith: pin,
			endorsedBy: records.endorsements)
		if let unprovenPin = reading?.unprovenPin, unprovenPin == unproven?.unprovenPin {
			reading = .discontinuous(unprovenPin)
		}
		let keyPackage = reading?.pinKeyPackage(
			from: records.keyPackages, validatedBy: scheme)
		switch reading {
		case .accepted(let accepted): pin = accepted
		case .discontinuous(let accepted):
			if let pin {
				startOver(from: pin.descriptor, to: accepted.descriptor, now: now)
			}
			pin = accepted
		case .unendorsed(_, let holding, _): pin = holding
		case .stale, nil: break
		}
		peerRelay = keyPackage?.relay ?? peerRelay
		keepKeyPackages(of: records, by: scheme)
		retryHeld(knowing: records.descriptors, now: now)
		return (reading, keyPackage)
	}

	/// Cuts off what belongs to the peer's old key, before anything of the new one's is used.
	private mutating func startOver(
		from old: IdentityDescriptor, to new: IdentityDescriptor, now: Date
	) {
		grants.restartStream(of: peerIndex)
		sent.closeFrames(to: peerIndex)
		let lost = received.restartStream(
			of: peerIndex, from: old.lineageID, to: new.lineageID, atDepth: new.depth)
		let (count, overflows) = lost.addingReportingOverflow(
			keyChangeNotice?.lostMessageCount ?? 0)
		keyChangeNotice = KeyChangeNotice(lostMessageCount: overflows ? .max : count)

		activate(nil, now: now)
		for index in sessions.indices {
			sessions[index].isOver = true
		}
		deliveries = []
	}

	/// Adds to each pending Welcome the records that hold the KeyPackage it names.
	private mutating func keepKeyPackages(
		of records: PeerRecords, by scheme: some SessionScheme<Group>
	) {
		let holders =
			records.keyPackages.compactMap(ReplacedKeyPackageRecord.init)
			+ records.replacedKeyPackages
		for holder in holders where holder.repository == peer {
			let contents = scheme.validatedContents(
				of: holder.record.keyPackage, resolvingFrom: holder.record.objects)
			for index in welcomes.indices
			where welcomes[index].initiatorKeyPackage == contents?.reference
				&& !welcomes[index].records.contains(holder)
			{
				welcomes[index].records.append(holder)
			}
		}
	}

	// MARK: Forming sessions

	/// Returns whether this member can't send as `own` before it starts a session, or accepts one.
	///
	/// It is true also if `own` succeeded the key with which this member founded the active session,
	/// and the peer hasn't answered there: "the recipient will not accept the earlier Welcome" (spec
	/// section 8.1). What was sent there is probably lost. The peer's acknowledgements in the new
	/// session tell so, and only the user sends it again.
	///
	/// After a succession, start a session where this is true for the new descriptor and false for an
	/// earlier one of the lineage. Where it is true for all of them there is no session to replace: the
	/// user may have declined the peer, for example.
	///
	/// It is true for a descriptor of a new lineage too. Then call `startLineage` first.
	///
	/// - Parameter own: This member's current descriptor, as `OwnIdentity` has it.
	public func needsSession(as own: IdentityDescriptor) -> Bool {
		guard let activeSession else { return true }
		let seated = activeSession.session.ownSeat.descriptor
		return seated.lineageID != own.lineageID
			|| (activeSession.unansweredGrant != nil && seated.depth < own.depth)
	}

	/// Returns whether this member's leaf in the active session presents the descriptor `own`.
	///
	/// It is `false` if there is no active session.
	///
	/// After a routine succession, do nothing where it is `false`, unless `needsSession(as:)` is
	/// `true`: `send` takes `own` up. That waits for this member's turn and for something to send.
	/// So if someone else may hold this member's keys, start a session in each conversation where this
	/// is `false`, once the new key record is read. Leave out those without a session to replace, where
	/// `needsSession(as:)` is `true` for every earlier descriptor too.
	///
	/// The earlier sessions keep the old leaf, and still receive until they are out of use. If the peer
	/// writes in one it becomes active again, and this is `false` until `send` takes `own` up there.
	/// A new KeyPackage without a succession isn't enough against such a holder, who can then go on
	/// founding sessions as this member (spec section 14.9).
	public func presents(_ own: IdentityDescriptor) -> Bool {
		activeSession?.session.ownSeat.descriptor == own
	}

	private var activeSession: PooledSession<Group>? {
		sessions.first { $0.id == activeSessionID }
	}

	/// Founds a session with the peer's current KeyPackage, which becomes the active one, and adds
	/// its Welcome to `deliveries`.
	///
	/// It can be called at any time. A new session "is always a way out of an old one" (spec
	/// section 8.5).
	///
	/// The Welcomes that this member made with an earlier identity key, of whichever lineage, and that
	/// are still in `deliveries`, are removed: the peer won't accept them.
	///
	/// - Parameters:
	///   - records: The peer's records, read for this call. They are used as in `refresh`.
	///   - own: This member's current KeyPackage, read through its own key monitors.
	///   - content: A first message, which the Welcome brings, or `nil` for none. It is sent as by
	///     `send`.
	///   - thread: The thread to send `content` in, or `nil` for the default one.
	///   - pool: Gives the peer grants. If it is empty, a peer that holds none answers through this
	///     member's standing grant, for which it has to know this member's relay. Store it no later
	///     than the conversation.
	/// - Returns: What names the first message, or `nil` if there is none.
	/// - Throws: `ConversationError`, an error of the scheme, or one that says why a receiver would
	///   ignore `content`. Then nothing that the records said is kept either, not even a change of the
	///   peer's identity key, so call `refresh` with them.
	@discardableResult
	public mutating func startSession(
		with records: PeerRecords, from own: CurrentKeyPackage,
		sending content: Content? = nil, in thread: ThreadID? = nil,
		drawingOn pool: inout GrantPool, by scheme: some SessionScheme<Group>, now: Date
	) throws -> MessageRef? {
		var (next, nextPool) = (self, pool)
		guard let keyPackage = next.read(records, by: scheme, now: now).keyPackage,
			own.descriptor.lineageID == sent.lineage
		else { throw ConversationError.noUsableKeyPackage }
		// Before the first frame, so that this supply is the only one.
		let supplies = next.grants.topUp(from: &nextPool, now: now, minimum: 1)
		let first = try content.map {
			try next.makeFrame(
				carrying: $0, in: thread,
				toSeatOf: keyPackage.descriptor.lineageID, drawingOn: &nextPool,
				now: now)
		}
		let introduction = Introduction(
			grants: supplies, standingGrant: next.grants.standingGrant,
			firstFrame: first?.frame)
		let founded = try scheme.makeSession(
			from: own, to: keyPackage, readAt: records.readAt, introducing: introduction
		)
		guard let (session, welcome) = founded else { throw ConversationError.invalidLeaf }
		let outdated = next.sessions.filter {
			let seated = $0.session.ownSeat.descriptor
			return seated.lineageID != own.descriptor.lineageID
				|| seated.depth < own.descriptor.depth
		}.map(\.id)
		next.deliveries.removeAll { $0.foundedSessionID.map(outdated.contains) == true }
		next.add(session, introducing: introduction.standingGrant, now: now)
		next.deliveries.append(
			.welcome(welcome, through: next.grants.heldStandingGrant(from: peerIndex)))
		(self, pool) = (next, nextPool)
		return first?.write
	}

	/// Returns the first message that a pending Welcome brings, to show with the request before the
	/// user accepts, or `nil` if it brings none.
	///
	/// It is also `nil` if `accept` would not accept the Welcome with the same arguments: until then
	/// nothing tells that the peer wrote it. And it is `nil` if the records are the first news of a
	/// discontinuous change of the peer's identity key. This changes nothing, so first call `refresh`
	/// with the records, and show `keyChangeNotice` if it is set.
	public func firstMessage(
		of welcome: PendingWelcome, isAdmitted: Bool, with records: PeerRecords,
		as own: [IdentityDescriptor], by scheme: some SessionScheme<Group>, now: Date
	) -> Write? {
		var copy = self
		let reading = copy.refresh(with: records, by: scheme, now: now)
		if case .discontinuous = reading { return nil }
		return copy.accept(
			welcome, isAdmitted: isAdmitted, with: records, under: reading, as: own,
			by: scheme, now: now
		).firstMessage
	}

	/// Accepts a pending Welcome if everything it depends on holds now. Its session becomes the
	/// active one, and the messages that came with the Welcome or before this call go to `messages`.
	///
	/// - Parameters:
	///   - welcome: One of `welcomes`. Another is not accepted.
	///   - isAdmitted: Whether this member's contact policy admits the peer now. It doesn't matter
	///     for a Welcome that came through a standing grant or a predecessor's grant.
	///   - records: The peer's records, read for this call. They are used as in `refresh`.
	///   - own: This member's descriptors in its current lineage. If the conversation doesn't know of
	///     that lineage yet, the Welcome waits until `startLineage`. With one of a former lineage
	///     among them, it would be refused for good instead.
	/// - Returns: Whether this member is in the session. If not, the Welcome is gone from
	///   `welcomes` if it never can be accepted, and otherwise still waits there for a record, or for
	///   `startLineage`.
	@discardableResult
	public mutating func accept(
		_ welcome: PendingWelcome, isAdmitted: Bool, with records: PeerRecords,
		as own: [IdentityDescriptor], by scheme: some SessionScheme<Group>, now: Date
	) -> Bool {
		let reading = refresh(with: records, by: scheme, now: now)
		return accept(
			welcome, isAdmitted: isAdmitted, with: records, under: reading, as: own,
			by: scheme, now: now
		).isAccepted
	}

	/// Does what `accept` says once `refresh` has returned `reading`. Also returns the first
	/// message, if the Welcome was accepted and brought one.
	private mutating func accept(
		_ welcome: PendingWelcome, isAdmitted: Bool, with records: PeerRecords,
		under reading: KeyRecordReading?, as own: [IdentityDescriptor],
		by scheme: some SessionScheme<Group>, now: Date
	) -> (isAccepted: Bool, firstMessage: Write?) {
		let own = own.filter { $0.lineageID == sent.lineage }
		guard !own.isEmpty, let index = welcomes.firstIndex(where: { $0.id == welcome.id })
		else { return (false, nil) }
		let pending = welcomes[index]
		let decision = welcomeBook.accept(
			pending.welcome, isAdmitted: isAdmitted || pending.bypassesPolicy,
			from: pending.records, under: reading,
			as: own, by: scheme)
		switch decision {
		case .held: return (false, nil)
		case .refused:
			welcomes.remove(at: index)
			discardUnclaimed(afterWelcomeFrom: pending.route)
			return (false, nil)
		case .accepted(let session, let introduction):
			welcomes.remove(at: index)
			grants.receive(grants: introduction.grants, from: peerIndex)
			grants.receive(
				introducedStandingGrant: introduction.standingGrant, from: peerIndex
			)
			let pooled = add(session, now: now)
			let firstMessage = introduction.firstFrame.flatMap {
				takeFrame($0, in: pooled, now: now)
			}
			retryHeld(knowing: records.descriptors, now: now)
			return (true, firstMessage)
		}
	}

	/// Adds a session that was just formed, and makes it the active one.
	///
	/// - Parameter standingGrant: The one in the introduction, if this member founded the session.
	@discardableResult
	private mutating func add(
		_ session: OneToOneSession<Group>, introducing standingGrant: MailboxKey? = nil,
		now: Date
	) -> PooledSession<Group> {
		let pooled = PooledSession(
			session: session, formedAt: now, lastUsedAt: now,
			unansweredGrant: standingGrant)
		sessions.append(pooled)
		activate(pooled.id, now: now)
		return pooled
	}

	/// Disposes of a pending Welcome that the user doesn't want.
	///
	/// Unless it came through a standing grant, what the DID mailbox brought and is held goes too. That
	/// stays if another such Welcome waits or this member is in a session that isn't over: which of
	/// them a message belongs to can't be told. What comes for this Welcome later is held, and shows
	/// nothing.
	public mutating func decline(_ welcome: PendingWelcome) {
		guard let index = welcomes.firstIndex(where: { $0.id == welcome.id }) else {
			return
		}
		let removed = welcomes.remove(at: index)
		welcomeBook.dispose(of: removed.welcome)
		discardUnclaimed(afterWelcomeFrom: removed.route)
	}

	// MARK: This member's lineage

	/// Goes on under a new lineage of this member, to which nothing leads from the one before.
	///
	/// Its messages are numbered from 1 again, and it can't send before a new session is formed. It
	/// still receives in the old sessions, until the peer reads the new key.
	///
	/// Once this member has a new lineage, make this the next call in every conversation. Until then
	/// `accept` leaves the Welcomes to the new lineage's KeyPackage waiting.
	///
	/// Does nothing if `own` is another member's descriptor, or of the lineage in use.
	///
	/// - Parameter standingGrant: One taken from the pool, which replaces the current one.
	public mutating func startLineage(
		as own: IdentityDescriptor, standingGrant: MailboxKey, now: Date
	) {
		guard own.claim.did == self.own, own.lineageID != sent.lineage,
			let ownIndex = cohort.index(of: self.own)
		else { return }
		sent = SentStream(ownIndex: ownIndex, lineage: own.lineageID)
		ownViewOrdinal += 1
		grants.replaceStandingGrant(with: standingGrant, now: now)
		activate(nil, now: now)
	}
}

extension PeerRecords {
	/// Every descriptor in the key records, whatever became of the record.
	///
	/// A leaf credential names its descriptor by a hash, so it doesn't matter who supplies it.
	fileprivate var descriptors: [IdentityDescriptor] {
		keys.map(\.record).flatMap { [$0.identityDescriptor] + $0.succession.map(\.from) }
			.compactMap {
				try? StrictCBOR.decodeCanonical(IdentityDescriptor.self, from: $0)
			}
	}
}

extension KeyRecordReading {
	/// The pin to store if the application accepts a key that nothing proves, or `nil` if the
	/// reading needs no consent.
	fileprivate var unprovenPin: Pin? {
		switch self {
		case .unendorsed(_, _, let accepting), .stale(let accepting): accepting
		case .accepted, .discontinuous: nil
		}
	}
}
