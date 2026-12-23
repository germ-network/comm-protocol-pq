import Crypto
import Foundation

extension Conversation {
	// MARK: Sending

	/// Sends `content` on the active session: adds it to `messages` and `deliveries`.
	///
	/// If `identity` is a successor of the one that this member has in the session, the session takes
	/// it up with this member's next commit, which the message carries if one can be made now.
	///
	/// This throws `noSession` whenever `needsSession(as:)` is true for `identity`, so also if the peer
	/// hasn't answered in a session founded before a succession. Then start a session, sending
	/// `content` with it.
	///
	/// - Parameters:
	///   - thread: The thread to send it in, or `nil` for the default one. A further write to a
	///     message moves the message to it.
	///   - identity: This member's current identity. Pass `nil` to take up nothing, such as if this
	///     member's own record doesn't name its key yet, or the key isn't at hand.
	///   - pool: Tops up the peer's grants. Store it no later than the conversation.
	/// - Returns: What names the write.
	/// - Throws: `ConversationError`, an error of the scheme, or one that says why a receiver would
	///   ignore `content`.
	@discardableResult
	public mutating func send(
		_ content: Content, in thread: ThreadID? = nil, takingUp identity: OwnIdentity?,
		drawingOn pool: inout GrantPool, now: Date
	) throws -> MessageRef {
		guard let index = sessions.firstIndex(where: { $0.id == activeSessionID }),
			identity.map({ !needsSession(as: $0.descriptor) }) ?? true
		else { throw ConversationError.noSession }
		var (next, nextPool) = (self, pool)
		let address = next.grants.takeAddress(for: peerIndex, now: now)
		if peerRelay == nil {
			guard case .grant = address else { throw ConversationError.unreachable }
		}
		var session = sessions[index].session
		let (frame, write) = try next.makeFrame(
			carrying: content, in: thread,
			toSeatOf: session.peerSeat.descriptor.lineageID, drawingOn: &nextPool,
			now: now)

		let ownLeaf = session.group.ownLeaf
		let depth = session.ownSeat.descriptor.depth
		let successor = identity.flatMap { $0.descriptor.depth > depth ? $0 : nil }
		let body = try session.group.protect(
			frame,
			certifyingNewLeafKeyWith: successor.map { successor in
				{ try successor.leafCredential(for: $0, replacing: ownLeaf) }
			})
		if session.group.ownLeaf != ownLeaf {
			let verdict = session.ownSeat.checkCommit(to: session.group.ownLeaf) { _ in
				successor?.descriptor
			}
			guard case .valid(let seat) = verdict else {
				throw ConversationError.invalidLeaf
			}
			session.ownSeat = seat
		}
		next.sessions[index].session = session
		next.deliveries.append(.message(body, to: address))
		(self, pool) = (next, nextPool)
		return write
	}

	/// Makes the encoded envelope of the next frame, and records it and its write as sent.
	///
	/// If it throws, drop this value and `pool`: they may have changed.
	///
	/// - Parameter lineage: The lineage of the peer's seat in the session that will carry it.
	mutating func makeFrame(
		carrying content: Content, in thread: ThreadID?, toSeatOf lineage: LineageID,
		drawingOn pool: inout GrantPool, now: Date
	) throws -> (frame: Data, write: MessageRef) {
		let encoded = try StrictCBOR.encode(content)
		let write = try Write(
			encoded, by: own, in: cohort, viewOrdinal: ownViewOrdinal,
			seq: sent.lastSeq + 1, thread: thread)
		let (seq, acks) = sent.takeNextFrame(
			writing: write.reference, toSeats: [peerIndex: lineage],
			acknowledging: received)
		let frame = CohortEnvelope(
			seq: seq, content: encoded, thread: thread, acks: acks,
			grants: grants.topUp(from: &pool, now: now),
			standingGrant: grants.includeStandingGrant(inFrame: seq))
		messages.apply(write)
		deliveryStates[write.reference] = .sent
		return (try StrictCBOR.encode(frame), write.reference)
	}

	/// Returns what is known of the fate of a write this member sent, or `nil` if it sent none
	/// with that reference.
	public func deliveryState(of write: MessageRef) -> DeliveryState? {
		deliveryStates[write]
	}

	// MARK: Receiving

	/// Takes a body from the peer, whether a message or a Welcome.
	///
	/// A message goes to `messages`, or if its session is over to `doubtfulWrites`. What can't be
	/// taken yet is held, and tried again by each call that could change that. A Welcome goes to
	/// `welcomes`. A message may come before the Welcome to its session, and waits until that is
	/// accepted.
	///
	/// Acknowledge it to the relay once the conversation is stored.
	///
	/// - Parameters:
	///   - body: The body, without the relay's signed payload that wraps one at a DID mailbox.
	///   - route: The way it came. A body at a mailbox whose key isn't in `grants.ownMailboxKeys` is
	///     ignored, and so is a message at the DID mailbox of a peer that isn't admitted. A Welcome of
	///     such a peer is disposed of. At a predecessor's grant, only a Welcome is kept to wait.
	public mutating func receive(
		_ body: Data, through route: DeliveryRoute, by scheme: some SessionScheme<Group>,
		now: Date
	) {
		discardExpired(now: now)
		if let key = route.key, !grants.ownMailboxKeys.contains(key) { return }
		guard takenBodies[Self.digest(of: body)] == nil,
			!heldBodies.contains(where: { $0.body == body })
		else { return }
		let arrived = HeldBody(body: body, key: route.key, receivedAt: now)
		let takesMessages = route != .didMailbox(isAdmitted: false)
		if takesMessages, take(arrived, now: now) {
			retryHeld(now: now)
		} else if let welcome = scheme.inspect(body) {
			hold(welcome, from: route, now: now)
		} else if takesMessages, route != .predecessorGrant {
			heldBodies.append(arrived)
		}
	}

	private mutating func hold(
		_ welcome: InspectedWelcome, from route: DeliveryRoute, now: Date
	) {
		guard !welcomes.contains(where: { $0.id == welcome.groupID }),
			!welcomeBook.decided.contains(welcome.groupID)
		else { return }
		let isAdmitted =
			switch route {
			case .mailbox(let key): grants.registeredStandingGrants.contains(key)
			case .didMailbox(let isAdmitted): isAdmitted
			case .predecessorGrant: true
			}
		guard welcomeBook.admit(welcome, isAdmitted: isAdmitted) else {
			discardUnclaimed(afterWelcomeFrom: route)
			return
		}
		welcomes.append(
			PendingWelcome(
				welcome: welcome, route: route, receivedAt: now))
	}

	/// Discards what the DID mailbox brought and is held, if no Welcome and no session is left
	/// that could open it. Call it whenever a Welcome that came by `route` was disposed of.
	///
	/// A Welcome to a mailbox that this member gave counts for nothing here. Who founds a session
	/// through one also writes there, and anyone who learnt of it can put a Welcome there.
	///
	/// Any session that isn't over keeps all of it: one may be a commit that waits for a key, and
	/// without that the session would never open what comes after it.
	mutating func discardUnclaimed(afterWelcomeFrom route: DeliveryRoute) {
		guard route.key == nil, !welcomes.contains(where: { $0.route.key == nil }),
			sessions.allSatisfy(\.isOver)
		else { return }
		heldBodies.removeAll { $0.key == nil }
	}

	private static func digest(of body: Data) -> Data {
		Data(SHA256.hash(data: body))
	}

	/// Tries again to take what is held, until nothing more can be taken: one body can open the
	/// way for another.
	///
	/// - Parameter known: Descriptors of the peer's, besides the pinned one.
	mutating func retryHeld(knowing known: [IdentityDescriptor] = [], now: Date) {
		var count: Int
		repeat {
			let held = heldBodies
			count = held.count
			heldBodies = held.filter { !take($0, knowing: known, now: now) }
		} while heldBodies.count < count
	}

	/// Takes a body in the session that opens it, or returns `false` and changes nothing if it has
	/// to wait.
	///
	/// A body with an invalid commit is discarded, and its session stays as it was.
	private mutating func take(
		_ arrived: HeldBody, knowing known: [IdentityDescriptor] = [], now: Date
	) -> Bool {
		guard let pin else { return false }
		let activeFirst = sessions.indices.sorted {
			sessions[$0].id == activeSessionID && sessions[$1].id != activeSessionID
		}
		for index in activeFirst {
			var session = sessions[index].session
			guard let opened = try? session.group.unprotect(arrived.body) else {
				continue
			}
			if let leaf = opened.committedLeaf {
				let verdict = session.peerSeat.checkCommit(to: leaf) { reference in
					([pin.descriptor] + known).first {
						$0.reference == reference
					}
				}
				switch verdict {
				case .valid(let seat): session.peerSeat = seat
				case .invalid:
					takenBodies[Self.digest(of: arrived.body)] = now
					return true
				case .unresolved: return false
				}
			}
			switch session.peerSeat.binding(under: pin) {
			case .ahead: return false
			case .broken:
				if sessions[index].id == activeSessionID {
					activate(nil, now: now)
				}
				sessions[index].isOver = true
			case .current, .pending: break
			}
			sessions[index].session = session
			if !sessions[index].isOver {
				recordUse(ofSessionAt: index, now: now)
				if let key = arrived.key {
					grants.recordDelivery(to: key, from: peerIndex)
				}
			}
			takenBodies[Self.digest(of: arrived.body)] = now
			if let frame = opened.frame {
				takeFrame(frame, in: sessions[index], now: now)
			}
			return true
		}
		return false
	}

	/// Records that the peer wrote in a session that isn't over, which answers its Welcome.
	private mutating func recordUse(ofSessionAt index: Int, now: Date) {
		sessions[index].lastUsedAt = now
		if let standingGrant = sessions[index].unansweredGrant {
			grants.recordJoin(by: peerIndex, introducedWith: standingGrant)
			sessions[index].unansweredGrant = nil
			let id = sessions[index].id
			deliveries.removeAll { $0.foundedSessionID == id }
		}
	}

	/// Takes a frame that `pooled`, one of `sessions`, brought.
	///
	/// - Returns: Its write if that went to `messages`.
	@discardableResult
	mutating func takeFrame(
		_ encoded: Data, in pooled: PooledSession<Group>, now: Date
	) -> Write? {
		guard let frame = try? StrictCBOR.decode(CohortEnvelope.self, from: encoded) else {
			return nil
		}
		let sender = pooled.session.peer
		let receipt = pooled.isOver ? nil : received.receive(frame.seq, from: sender)
		if let receipt {
			takeAllButContent(of: frame, in: pooled.session)
			if receipt.isHighest,
				pooled.session.ownSeat.descriptor.lineageID == sent.lineage
			{
				activate(pooled.id, now: now)
			}
		}

		// There is no view yet if the session was over before any frame was taken.
		let viewOrdinal = received.viewOrdinal(for: sender) ?? 0
		guard let content = frame.content,
			let write = try? Write(
				content, by: peer, in: cohort, viewOrdinal: viewOrdinal,
				seq: frame.seq, thread: frame.thread)
		else { return nil }
		guard receipt != nil else {
			doubtfulWrites.append(write)
			return nil
		}
		messages.apply(write)
		return write
	}

	/// Takes the acknowledgements and grants of a frame of the current view.
	private mutating func takeAllButContent(
		of frame: CohortEnvelope, in session: OneToOneSession<Group>
	) {
		let outcome = sent.apply(
			frame.acks, from: session.peer,
			ownLineage: session.ownSeat.descriptor.lineageID)
		for write in outcome.lost.values {
			deliveryStates[write] = .notDelivered
		}
		for (seq, write) in outcome.confirmed {
			deliveryStates[write] = .delivered
			grants.recordConfirmation(ofFrame: seq, by: peerIndex)
		}
		grants.receive(grants: frame.grants, from: peerIndex)
		if let standingGrant = frame.standingGrant {
			grants.receive(
				standingGrant: standingGrant, from: peerIndex, inFrame: frame.seq)
		}
	}

	/// Moves one of `doubtfulWrites` to `messages`, where it ranks by the identity key that its
	/// session was formed with. Does nothing if `write` isn't one of them.
	public mutating func show(_ write: Write) {
		guard let index = doubtfulWrites.firstIndex(of: write) else { return }
		messages.apply(doubtfulWrites.remove(at: index))
	}

	// MARK: Waiting

	/// Since when messages have been waiting that no session formed later replaces, or `nil` if none
	/// is.
	///
	/// If a Welcome is pending, they may be waiting for that. Otherwise read the peer's records again
	/// and call `refresh`. After a wait of the application's choosing, start a new session; the
	/// messages stay held (spec section 14.11).
	///
	/// While this member is in no session that isn't over, what came through the DID mailbox doesn't
	/// count: only a Welcome helps with that, and this member may have declined it.
	///
	/// - Complexity: O(*n*) in the number of sessions and of messages held.
	public var stalledSince: Date? {
		let lastFormedAt = sessions.filter { !$0.isOver }.map(\.formedAt).max()
		let stalled = heldBodies.filter { held in
			lastFormedAt.map { held.receivedAt >= $0 } ?? (held.key != nil)
		}
		return stalled.map(\.receivedAt).min()
	}

	/// Discards what nothing can still need: whatever was held for an absence horizon, the sessions
	/// out of use for as long, and Welcomes that it is too late to deliver.
	///
	/// Every call that receives or reads records does it too. Call it now and then in a conversation
	/// where nothing arrives.
	public mutating func discardExpired(now: Date) {
		let start = now - Retention.absenceHorizon
		takenBodies = takenBodies.filter { $0.value > start }
		grants.forgetExpiredGrants(now: now)
		heldBodies.removeAll { $0.receivedAt <= start }
		for expired in welcomes where expired.receivedAt <= start {
			decline(expired)
		}

		let late = deliveries.filter { $0.isLate(at: now) }
		deliveries.removeAll(where: late.contains)
		if late.contains(where: { $0.foundedSessionID == activeSessionID }) {
			activate(nil, now: now)
		}
		sessions.removeAll { $0.id != activeSessionID && $0.lastUsedAt <= start }
	}
}

extension Delivery {
	/// The id of the session that a Welcome is to, or `nil` for a message.
	fileprivate var foundedSessionID: Data? {
		if case .welcome(let welcome, _) = self { welcome.groupID } else { nil }
	}

	/// Whether it is a Welcome that may not be delivered any more.
	fileprivate func isLate(at now: Date) -> Bool {
		if case .welcome(let welcome, _) = self {
			welcome.deliverableBody(at: now) == nil
		} else {
			false
		}
	}
}
