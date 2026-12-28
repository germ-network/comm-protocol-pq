import Foundation
import Testing

@testable import CommProtocol

@Suite("Several sessions")
struct ConversationPoolTests {
	@Test("Two members that found sessions at once receive in both and come to send in one")
	func convergesAfterGlare() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		try bob.start(with: alice)
		let founded = [alice, bob].map(\.chat.activeSessionID)
		#expect(founded[0] != founded[1])
		try alice.deliver(to: &bob)
		try bob.deliver(to: &alice)
		try alice.accept(from: bob)
		try bob.accept(from: alice)
		#expect([alice, bob].map(\.chat.activeSessionID) == founded.reversed())

		try alice.say("one")
		try bob.say("two")
		try alice.deliver(to: &bob)
		try bob.deliver(to: &alice)
		try alice.say("three")
		try alice.deliver(to: &bob)
		#expect(alice.chat.activeSessionID == bob.chat.activeSessionID)
		try bob.say("four")
		try bob.deliver(to: &alice)
		#expect(alice.chat.activeSessionID == bob.chat.activeSessionID)
		for side in [alice, bob] {
			#expect(side.chat.texts == ["four", "one", "three", "two"])
			#expect(side.chat.sessions.count == 2)
		}
	}

	@Test("A late message arrives in an older session and doesn't make it active")
	func movesOnlyForward() throws {
		var (alice, bob) = try makeAcquaintances()
		let older = bob.chat.activeSessionID
		try alice.say("late")
		let late = alice.chat.deliveries.removeLast()
		try alice.start(joinedBy: &bob)
		let newer = bob.chat.activeSessionID
		#expect(newer != older)
		try alice.say("new")
		try alice.deliver(to: &bob)
		try bob.receive(late)
		#expect(bob.chat.texts == ["Hi", "late", "new"])
		#expect(bob.chat.activeSessionID == newer)

		// Alice goes back to the older one, as if she had not founded the newer one.
		alice.chat.activeSessionID = older
		try alice.say("newest")
		try alice.deliver(to: &bob)
		#expect(bob.chat.activeSessionID == older)
	}

	@Test(
		"After a forged, very high number every later message still arrives, and a new session becomes active"
	)
	func survivesForgedNumber() throws {
		var (alice, bob) = try makeAcquaintances()
		let older = bob.chat.activeSessionID
		let forged = try alice.chat.sessions[0].session.group.protect(
			StrictCBOR.encode(
				CohortEnvelope(
					seq: .max,
					content: StrictCBOR.encode(Content.text("forged")))))
		try bob.receive(
			.message(forged, to: .standingGrant(bob.chat.grants.standingGrant)))
		#expect(bob.chat.texts == ["Hi", "forged"])

		try alice.say("one")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "forged", "one"])
		try alice.start(joinedBy: &bob)
		#expect(bob.chat.activeSessionID != older)
		#expect(bob.chat.activeSessionID == alice.chat.activeSessionID)
		try alice.say("two")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "forged", "one", "two"])
		#expect(bob.chat.activeSessionID == alice.chat.activeSessionID)
	}

	@Test("Founding or accepting a session makes it active, whatever numbers were seen")
	func activatesFormedSession() throws {
		var (alice, bob) = try makeAcquaintances()
		for number in 1...3 {
			try alice.say("\(number)")
			try alice.deliver(to: &bob)
			try bob.say("\(number) too")
			try bob.deliver(to: &alice)
		}
		let older = alice.chat.activeSessionID
		#expect(bob.chat.activeSessionID == older)
		try bob.start(with: alice)
		#expect(bob.chat.sessions.map(\.id) == [older, bob.chat.activeSessionID])
		try bob.deliver(to: &alice)
		#expect(alice.chat.activeSessionID == older)
		try alice.accept(from: bob)
		#expect(alice.chat.activeSessionID == bob.chat.activeSessionID)
		#expect(alice.chat.sessions.count == 2)
	}

	@Test("A session can be founded while the peer still has all its grants")
	func foundsWithFullSupply() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(joinedBy: &bob)
		let first = alice.chat.grants.ownMailboxKeys
		#expect(first.count == 9)
		try alice.start(joinedBy: &bob)
		#expect(alice.chat.grants.ownMailboxKeys.count == 10)
		for number in 1...9 { try bob.say("\(number)") }
		#expect(bob.chat.deliveries.allSatisfy { $0.grant != nil })
	}

	@Test("A session this member founded is unanswered until the peer writes in it")
	func staysUnansweredUntilPeerWrites() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		#expect(alice.chat.sessions.map(\.unansweredGrant) == [MailboxKey(number: 201)])
		// Alice's application stops before it records that this was delivered.
		try bob.receive(try #require(alice.chat.deliveries.first))
		try bob.accept(from: alice)
		#expect(bob.chat.sessions.map(\.unansweredGrant) == [nil])

		// An answer in one session leaves the other unanswered, and its Welcome to deliver.
		try alice.start(with: bob)
		#expect(alice.chat.deliveries.count == 2)
		try bob.say("Hi")
		try bob.deliver(to: &alice)
		#expect(
			alice.chat.sessions.map(\.unansweredGrant) == [
				nil, MailboxKey(number: 201),
			])
		#expect(alice.chat.deliveries.count == 1)
		guard case .welcome(let welcome, _) = alice.chat.deliveries.first else {
			Issue.record("No Welcome is left.")
			return
		}
		#expect(welcome.groupID == alice.chat.sessions[1].id)
	}

	@Test(
		"Once it is too late to deliver a Welcome, its session is no longer active and still receives"
	)
	func leavesUndeliveredSession() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		let founded = alice.chat.activeSessionID
		let welcome = try #require(alice.chat.deliveries.first)
		var other = alice

		alice.chat.discardExpired(now: midnight + day)
		#expect(alice.chat.activeSessionID == founded)
		#expect(alice.chat.deliveries == [welcome])
		alice.chat.discardExpired(now: midnight + day + 1)
		#expect(alice.chat.needsSession)
		#expect(alice.chat.deliveries.isEmpty)

		// The relay had accepted it before the application could tell.
		try bob.receive(welcome)
		try bob.accept(from: alice)
		try bob.say("Hi")
		try bob.deliver(to: &alice, at: midnight + 2 * day)
		#expect(alice.chat.texts == ["Hi"])
		#expect(alice.chat.activeSessionID == founded)

		// Another session is not affected.
		try other.start(with: bob, at: midnight + day / 2)
		let active = other.chat.activeSessionID
		other.chat.discardExpired(now: midnight + day + 1)
		#expect(other.chat.activeSessionID == active)
		#expect(other.chat.deliveries.count == 1)
	}

	@Test(
		"A session is dropped an absence horizon after its last use, and never while active or in use"
	)
	func dropsIdleSessions() throws {
		var (alice, bob) = try makeAcquaintances()
		let first = try #require(alice.chat.activeSessionID)
		func ids(at days: Double) -> [Data] {
			var chat = alice.chat
			chat.discardExpired(now: midnight + days * day)
			return chat.sessions.map(\.id)
		}
		#expect(ids(at: 1000) == [first])

		try bob.say("late")
		let late = bob.chat.deliveries.removeLast()
		alice.pool.add(
			grants(61...90, host: "alice.example.com", mintedAt: midnight + 100 * day))
		bob.pool.add(
			grants(161...190, host: "bob.example.com", mintedAt: midnight + 100 * day))
		try alice.start(joinedBy: &bob, at: midnight + 100 * day)
		let second = try #require(alice.chat.activeSessionID)
		// The first was active until then.
		#expect(ids(at: 189.9) == [first, second])
		#expect(ids(at: 190) == [second])

		try bob.say("new", at: midnight + 101 * day)
		try bob.deliver(to: &alice, at: midnight + 101 * day)
		// Its grant expired a month after the start, so its mailbox still counts.
		try alice.receive(late, at: midnight + 110 * day)
		#expect(alice.chat.texts == ["Hi", "late", "new"])
		#expect(alice.chat.activeSessionID == second)
		#expect(ids(at: 199.9) == [first, second])
		#expect(ids(at: 200) == [second])
		#expect(ids(at: 1000) == [second])
	}
}
