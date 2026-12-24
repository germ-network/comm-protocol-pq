import Foundation
import Testing

@testable import CommProtocol

@Suite("Changes of identity key")
struct ConversationKeyChangeTests {
	@Test(
		"After a proven succession the session, the stream and delivery go on, with no notice"
	)
	func continuesAcrossSuccession() throws {
		var (alice, bob) = try makeAcquaintances()
		let session = alice.chat.activeSessionID
		let reference = try alice.say("one")
		try bob.succeed(seed: 3)
		let reading = try alice.refresh(from: bob)
		#expect(reading?.acceptedPin == alice.chat.pin)
		#expect(alice.chat.keyChangeNotice == nil)
		#expect(alice.chat.activeSessionID == session)
		#expect(alice.chat.deliveries.count == 1)

		try alice.deliver(to: &bob)
		try bob.say("two")
		try bob.say("three", takingUp: bob.member.identity)
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == ["Hi", "one", "three", "two"])
		#expect(alice.chat.doubtfulWrites.isEmpty)
		#expect(alice.chat.deliveryState(of: reference) == .delivered)
		#expect(alice.chat.received.view(of: 1)?.ordinal == 0)
		#expect(alice.chat.received.view(of: 1)?.holeCount == 0)
		#expect(alice.chat.activeSessionID == session)
		try alice.say("four")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts.contains("four"))
	}

	@Test(
		"After a discontinuous change nothing is sent in the old sessions, and the notice counts what was lost in every change since it was shown"
	)
	func replacesSessions() throws {
		var (alice, bob) = try makeAcquaintances()
		/// Has Bob say two things, of which only the second arrives, and then change his key.
		func changeKey(seed: UInt8) throws -> KeyRecordReading? {
			try bob.say("lost \(seed)")
			bob.chat.deliveries.removeLast()
			try bob.say("\(seed)")
			try bob.deliver(to: &alice)
			try bob.startLineage(seed: seed, standingGrant: 200 + seed)
			return try alice.refresh(from: bob)
		}

		guard case .discontinuous(let pin) = try changeKey(seed: 3) else {
			Issue.record("The change is not discontinuous.")
			return
		}
		#expect(alice.chat.pin == pin)
		#expect(pin.descriptor == bob.member.identity.descriptor)
		#expect(alice.chat.keyChangeNotice?.lostMessageCount == 1)
		#expect(alice.chat.needsSession)
		#expect(throws: ConversationError.noSession) { try alice.say("Hello?") }
		try alice.refresh(from: bob)
		#expect(alice.chat.keyChangeNotice?.lostMessageCount == 1)

		try alice.start(joinedBy: &bob)
		_ = try changeKey(seed: 4)
		#expect(alice.chat.keyChangeNotice?.lostMessageCount == 2)
		alice.chat.keyChangeNotice = nil
		try alice.start(joinedBy: &bob)
		let index = try #require(
			bob.chat.sessions.firstIndex { $0.id == bob.chat.activeSessionID })
		let forged = try bob.chat.sessions[index].session.group.protect(
			StrictCBOR.encode(CohortEnvelope(seq: .max, content: Data())))
		try alice.receive(
			.message(forged, to: .standingGrant(alice.chat.grants.standingGrant)))
		_ = try changeKey(seed: 5)
		#expect(alice.chat.keyChangeNotice?.lostMessageCount == UInt64.max - 2)

		// No number that a peer chooses may stop the count.
		try alice.start(joinedBy: &bob)
		for number in 1...4 {
			try bob.say("lost \(number)")
			bob.chat.deliveries.removeLast()
		}
		_ = try changeKey(seed: 6)
		#expect(alice.chat.keyChangeNotice?.lostMessageCount == .max)
	}

	@Test(
		"A message from an old session after a discontinuous change enters no view and moves no active session, and the application may show it"
	)
	func setsOldSessionAside() throws {
		var (alice, bob) = try makeAcquaintances()
		let first = try bob.say("first")
		try bob.deliver(to: &alice)
		try bob.say("late edit", replacing: first)
		let late = bob.chat.deliveries.removeLast()
		try bob.startLineage(seed: 3, standingGrant: 203)
		try alice.refresh(from: bob)
		try alice.start(joinedBy: &bob)
		let active = alice.chat.activeSessionID
		try bob.say("edit", replacing: first)
		try bob.deliver(to: &alice)

		try alice.receive(late, at: midnight + 1)
		#expect(alice.chat.texts == ["Hi", "edit"])
		let write = try #require(alice.chat.doubtfulWrites.first)
		#expect(alice.chat.doubtfulWrites.map(\.text) == ["late edit"])
		#expect(alice.chat.activeSessionID == active)
		#expect(alice.chat.stalledSince == nil)
		#expect(alice.chat.received.view(of: 1)?.highest == 1)
		#expect(alice.chat.sessions[0].lastUsedAt == midnight)
		try alice.receive(late)
		#expect(alice.chat.doubtfulWrites.count == 1)

		// The new key's write is the later one, whatever the numbers.
		alice.chat.show(write)
		#expect(alice.chat.doubtfulWrites.isEmpty)
		#expect(alice.chat.texts == ["Hi", "edit"])
		#expect(alice.chat.messages.message(named: first)?.instances.count == 3)
		let shown = alice
		alice.chat.show(
			try Write(
				StrictCBOR.encode(Content.text("never came")), by: bobDID,
				in: alice.chat.cohort, viewOrdinal: 5, seq: 1))
		#expect(try alice.chat.snapshot == shown.chat.snapshot)
	}

	@Test("Acknowledgements and grants in a message from an old session change nothing")
	func ignoresRestOfOldFrames() throws {
		var (alice, bob) = try makeAcquaintances()
		var thief = bob
		// Of the same lineage, so that nothing else tells the old key's acknowledgements apart.
		try bob.succeed(seed: 3, withHop: false)
		try alice.refresh(from: bob)
		try alice.start(joinedBy: &bob)
		try bob.say("Hi again")
		try bob.deliver(to: &alice)
		let reference = try alice.say("one")
		let other = try alice.say("two")
		#expect(alice.chat.sent.lastSeq == 2)

		let stolen = MailboxKey(number: 240)
		let grant = Grant(
			key: stolen, host: "thief.example.com",
			expiry: Grant.expiry(mintedAt: midnight))
		let frame = CohortEnvelope(
			seq: 9, content: try StrictCBOR.encode(Content.text("old")),
			acks: [0: try #require(Ack(high: 2, bitmap: Data([0x80])))],
			grants: [0: Supply([grant])], standingGrant: stolen)
		try alice.receive(thief.protect(frame, to: alice.chat.grants.standingGrant))
		#expect(alice.chat.doubtfulWrites.map(\.text) == ["old"])
		#expect(alice.chat.deliveryState(of: reference) == .sent)
		#expect(alice.chat.deliveryState(of: other) == .sent)
		#expect(alice.chat.grants.heldStandingGrant(from: 1) == MailboxKey(number: 202))
		try alice.say("three")
		#expect(alice.chat.deliveries.last?.key == MailboxKey(number: 202))
		// Nor does the mailbox it came to tell what the new key has left.
		#expect(try alice.chat.deliveries.last?.frame?.grants == [:])
	}

	@Test("An old session stays over when its seat takes up the new key of the same lineage")
	func keepsOldSeatOut() throws {
		var (alice, bob) = try makeAcquaintances()
		try bob.succeed(seed: 3, withHop: false)
		guard case .discontinuous = try alice.refresh(from: bob) else {
			Issue.record("The change is not discontinuous.")
			return
		}
		try bob.say("one", takingUp: bob.member.identity)
		try bob.say("two")
		try bob.deliver(to: &alice)
		let seat = alice.chat.sessions[0].session.peerSeat
		#expect(seat.binding(under: try #require(alice.chat.pin)) == .current)
		#expect(alice.chat.texts == ["Hi"])
		#expect(alice.chat.doubtfulWrites.map(\.text) == ["one", "two"])
		#expect(alice.chat.sessions[0].isOver)
		// If shown, they rank below all that the new key's sessions bring.
		#expect(alice.chat.doubtfulWrites.map(\.viewOrdinal) == [0, 0])
		#expect(alice.chat.needsSession)
	}

	@Test("What was still to be delivered to the old key is not")
	func dropsOldDeliveries() throws {
		var (alice, bob) = try makeAcquaintances()
		let reference = try alice.say("one")
		try alice.start(with: bob)
		#expect(alice.chat.deliveries.count == 2)
		try bob.succeed(seed: 3, withHop: false)
		try alice.refresh(from: bob)
		#expect(alice.chat.deliveries.isEmpty)

		// What Bob then acknowledges as missing was never sent to the new key.
		try alice.start(joinedBy: &bob)
		try bob.say("Hi again")
		try bob.deliver(to: &alice)
		let next = try alice.say("two")
		try alice.deliver(to: &bob)
		try bob.say("Got it")
		try bob.deliver(to: &alice)
		#expect(alice.chat.deliveryState(of: next) == .delivered)
		#expect(alice.chat.deliveryState(of: reference) == .sent)
	}

	@Test(
		"After a discontinuous change the Welcome and messages take the DID mailbox, though grants and a standing grant were held"
	)
	func leavesOldMailboxes() throws {
		var (alice, bob) = try makeAcquaintances()
		try alice.say("one")
		#expect(alice.chat.deliveries.last?.grant != nil)
		#expect(alice.chat.grants.heldStandingGrant(from: 1) != nil)
		try bob.startLineage(seed: 3, standingGrant: 203)
		try alice.start(with: bob)
		try alice.say("two")
		#expect(alice.chat.deliveries.map(\.key) == [nil, nil])

		try alice.deliver(to: &bob)
		try bob.accept(from: alice)
		#expect(bob.chat.texts == ["Hi", "two"])
		try bob.say("Hi again")
		try bob.deliver(to: &alice)
		// Bob doesn't know that Alice dropped the grants he gave her. Her use of the standing grant
		// tells him.
		try alice.say("three")
		#expect(alice.chat.deliveries.last?.key == MailboxKey(number: 203))
		try alice.deliver(to: &bob)
		try bob.say("four")
		try bob.deliver(to: &alice)
		try alice.say("five")
		#expect(alice.chat.deliveries.last?.grant != nil)
	}

	@Test(
		"The new session brings the peer grants and the standing grant again, and takes the peer's new ones"
	)
	func startsOverWithNewKey() throws {
		/// Returns the two after they have talked and Bob has started a new lineage.
		func makeAcquaintancesWithNewKey() throws -> (alice: Side, bob: Side) {
			var (alice, bob) = try makeAcquaintances()
			try alice.say("one")
			try alice.deliver(to: &bob)
			try bob.say("two")
			try bob.deliver(to: &alice)
			try bob.startLineage(seed: 3, standingGrant: 203)
			return (alice, bob)
		}

		var (alice, bob) = try makeAcquaintancesWithNewKey()
		let keys = alice.chat.grants.ownMailboxKeys.count
		try alice.start(joinedBy: &bob)
		#expect(alice.chat.grants.ownMailboxKeys.count == keys + 8)
		try bob.say("Who are you?")
		try bob.deliver(to: &alice)
		#expect(alice.chat.grants.heldStandingGrant(from: 1) == MailboxKey(number: 203))
		try alice.say("Alice")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts.contains("Alice"))

		// Bob has lost everything with his old key. In a session that he founds, only a frame can
		// bring him the standing grant.
		(alice, bob) = try makeAcquaintancesWithNewKey()
		bob.chat = try #require(
			Conversation(
				as: bob.member.identity.descriptor, with: aliceDID,
				standingGrant: MailboxKey(number: 203)))
		try bob.start(joinedBy: &alice)
		try alice.say("Alice")
		let frame = try #require(try alice.chat.deliveries.last?.frame)
		#expect(frame.standingGrant == MailboxKey(number: 201))
		#expect(frame.grants[1]?.grants.count == 8)
		while alice.chat.deliveries.last?.grant != nil { try alice.say("Still there?") }
		let known = bob.chat.grants.ownMailboxKeys
		let arriving = alice.chat.deliveries.filter { $0.key.map(known.contains) == true }
		#expect(arriving.compactMap(\.grant).count == 8)
		#expect(arriving.last?.key == MailboxKey(number: 203))
	}

	@Test(
		"A Welcome that is the first news of a discontinuous change is accepted with the change"
	)
	func acceptsWelcomeWithNewKey() throws {
		var (alice, bob) = try makeAcquaintances()
		let old = alice.chat.activeSessionID
		try alice.say("never delivered")
		try bob.startLineage(seed: 3, standingGrant: 203)
		try bob.start(with: alice)
		try bob.deliver(to: &alice)
		#expect(alice.chat.keyChangeNotice == nil)
		let isIn = try alice.accept(from: bob)
		#expect(isIn)
		#expect(alice.chat.keyChangeNotice?.lostMessageCount == 0)
		#expect(alice.chat.sessions.map(\.isOver) == [true, false])
		#expect(alice.chat.activeSessionID == bob.chat.activeSessionID)
		#expect(alice.chat.activeSessionID != old)
		#expect(alice.chat.deliveries.isEmpty)
		#expect(alice.chat.grants.heldStandingGrant(from: 1) == MailboxKey(number: 203))
		try alice.say("Hi again")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "Hi again"])
	}

	@Test(
		"An unendorsed or stale key is accepted only if the application consented to that very reading, and then as a discontinuous change"
	)
	func acceptsUnproven() throws {
		func isDiscontinuous(_ reading: KeyRecordReading?) -> Bool {
			if case .discontinuous = reading { true } else { false }
		}
		/// Has Alice consent to `reading` of Bob's records, and checks that this makes no difference.
		func expectIgnored(_ reading: KeyRecordReading?, _ alice: Side, _ bob: Side) throws
		{
			var alice = alice
			let pin = alice.chat.pin?.descriptor
			#expect(!isDiscontinuous(try alice.refresh(from: bob, accepting: reading)))
			#expect(alice.chat.pin?.descriptor == pin)
			#expect(alice.chat.keyChangeNotice == nil)
			#expect(!alice.chat.needsSession)
		}
		func expectAccepted(_ reading: KeyRecordReading?, _ alice: Side, _ bob: Side) throws
		{
			var alice = alice
			#expect(isDiscontinuous(try alice.refresh(from: bob, accepting: reading)))
			#expect(alice.chat.pin?.descriptor == bob.member.identity.descriptor)
			#expect(alice.chat.keyChangeNotice != nil)
			#expect(alice.chat.needsSession)
			try alice.start(with: bob)
		}

		var (alice, bob) = try makeAcquaintances(authority: carolDID)
		let accepted = try alice.refresh(from: bob)
		try bob.succeed(seed: 3)
		let unendorsed = try alice.refresh(from: bob)
		try expectIgnored(nil, alice, bob)
		try expectIgnored(accepted, alice, bob)
		try expectAccepted(unendorsed, alice, bob)
		var later = bob
		try later.succeed(seed: 4)
		try expectIgnored(unendorsed, alice, later)

		// Its record is no later than the one that Alice has read.
		let stale = try Side(
			Member(
				Identity(
					seed: Data(repeating: 9, count: 32), claim: .atproto(bobDID)
				),
				"stale"), with: aliceDID, grants: 1...8, standingGrant: 204)
		let reading = try alice.refresh(from: stale)
		guard case .stale = reading else {
			Issue.record("The key is not stale.")
			return
		}
		try expectIgnored(nil, alice, stale)
		try expectIgnored(unendorsed, alice, stale)
		try expectAccepted(reading, alice, stale)

		// Even an unendorsed key ends the trust in a classical one.
		let classical = try Identity(
			seed: Data(repeating: 6, count: 32), suite: .suite0, claim: .atproto(bobDID)
		)
		let first = try classical.successor(seed: 7, authority: carolDID)
		let second = try first.successor(seed: 8)
		var chat = try #require(
			Conversation<InMemoryGroup>(
				as: alice.member.identity.descriptor, with: bobDID,
				standingGrant: MailboxKey(number: 1),
				pin: Pin(classical: classical.descriptor, replacing: nil)))
		let keyRecord = try second.keyRecord(
			through: [classical.hop(to: first), first.hop(to: second)], at: 3)
		chat.refresh(
			with: PeerRecords(keys: [keyRecord], readAt: midnight), by: alice.scheme(),
			now: midnight)
		#expect(chat.pin?.descriptor == classical.descriptor)
		#expect(chat.pin?.hasSeenPostQuantumKey == true)
	}

	@Test(
		"A session whose seat takes up a key that is no predecessor of the current one is over, and its messages are doubtful"
	)
	func endsForkedSession() throws {
		/// Has Bob take up a key made with his first one, which others see only in a record that
		/// they refuse.
		func fork(_ alice: inout Side, _ bob: inout Side) throws {
			let first = bob.member.identity
			let forked = try first.successor(seed: 8)
			try bob.succeed(seed: 3)
			try alice.refresh(from: bob)
			try bob.say("forked", takingUp: forked)
			try bob.say("after")
			try bob.deliver(to: &alice)
			#expect(alice.chat.doubtfulWrites.isEmpty)
			#expect(!alice.chat.needsSession)

			var records = bob.records()
			records.keys.append(
				try forked.keyRecord(
					through: [first.hop(to: forked)], counter: 1, at: 7))
			try alice.refresh(from: bob, with: records, at: midnight + 1)
		}

		var (alice, bob) = try makeAcquaintances()
		try fork(&alice, &bob)
		#expect(alice.chat.pin?.descriptor == bob.member.identity.descriptor)
		#expect(alice.chat.texts == ["Hi"])
		#expect(alice.chat.doubtfulWrites.map(\.text) == ["forked", "after"])
		#expect(alice.chat.needsSession)
		#expect(alice.chat.keyChangeNotice == nil)
		#expect(alice.chat.received.view(of: 1)?.highest == 1)

		// A session that is over is no way out for what comes later.
		alice.chat.receive(
			Data("later".utf8), through: .mailbox(alice.chat.grants.standingGrant),
			by: alice.scheme(),
			now: midnight - 1)
		#expect(alice.chat.stalledSince == midnight - 1)

		// Even if nothing came from Bob before, and Alice waits for his answer.
		(alice, bob) = try makeStrangers()
		try alice.start(joinedBy: &bob)
		try fork(&alice, &bob)
		#expect(alice.chat.doubtfulWrites.map(\.text) == ["forked", "after"])
		#expect(alice.chat.sessions[0].unansweredGrant != nil)
		#expect(alice.chat.needsSession)
	}

	@Test(
		"After this member starts a new lineage its later writes win, no old session is active, and old sessions still receive"
	)
	func startsOwnLineage() throws {
		var (alice, bob) = try makeAcquaintances()
		try alice.say("something")
		let reference = try alice.say("one")
		try alice.deliver(to: &bob)
		let successor = try alice.member.identity.successor(seed: 5)
		for descriptor in [successor.descriptor, bob.member.identity.descriptor] {
			let before = alice
			alice.chat.startLineage(
				as: descriptor, standingGrant: MailboxKey(number: 204),
				now: midnight)
			#expect(try alice.chat.snapshot == before.chat.snapshot)
		}

		try alice.startLineage(seed: 3, standingGrant: 203)
		#expect(alice.chat.needsSession)
		#expect(throws: ConversationError.noSession) { try alice.say("two") }
		#expect(alice.chat.grants.standingGrant == MailboxKey(number: 203))
		#expect(alice.chat.grants.registeredStandingGrants.count == 2)
		try bob.say("Still here")
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == ["Hi", "Still here", "one", "something"])
		#expect(alice.chat.doubtfulWrites.isEmpty)
		#expect(alice.chat.needsSession)

		try alice.start(joinedBy: &bob)
		#expect(bob.chat.keyChangeNotice != nil)
		try alice.say("edited", replacing: reference)
		#expect(alice.chat.sent.lastSeq == 1)
		try alice.deliver(to: &bob)
		for side in [alice, bob] {
			#expect(side.chat.texts == ["Hi", "Still here", "edited", "something"])
		}
		try bob.say("Seen")
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts.contains("Seen"))
	}

	@Test(
		"A Welcome to this member's new lineage waits until the conversation has started it, and one to a former lineage is refused"
	)
	func acceptsOnlyInCurrentLineage() throws {
		let (former, peer) = try makeAcquaintances()
		var (alice, bob) = (former, peer)
		try alice.publishLineage(seed: 3)
		let current = alice.member.identity.descriptor
		try bob.start(with: alice)
		try bob.deliver(to: &alice)
		var isIn = try alice.accept(from: bob, as: [current])
		#expect(!isIn)
		#expect(alice.chat.welcomes.count == 1)
		alice.chat.startLineage(
			as: current, standingGrant: MailboxKey(number: 203), now: midnight)
		isIn = try alice.accept(from: bob, as: [current])
		#expect(isIn)
		#expect(alice.chat.activeSessionID == bob.chat.activeSessionID)

		(alice, bob) = (former, peer)
		try alice.startLineage(seed: 3, standingGrant: 203)
		try bob.start(with: former)
		try bob.deliver(to: &alice)
		#expect(alice.chat.welcomes.count == 1)
		isIn = try alice.accept(from: bob)
		#expect(!isIn)
		#expect(alice.chat.welcomes.isEmpty)
		#expect(alice.chat.needsSession)
	}
}
