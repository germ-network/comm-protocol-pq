import Foundation
import Testing

@testable import CommProtocol

@Suite("Waiting for what is missing")
struct ConversationHoldTests {
	@Test(
		"A commit to an identity key not yet read waits with the messages after it, and all arrive once the key record is read"
	)
	func holdsUnresolvedCommit() throws {
		var (alice, bob) = try makeAcquaintances()
		let session = alice.chat.sessions[0].session
		try bob.succeed(seed: 3)
		try bob.say("one", takingUp: bob.member.identity)
		try bob.say("two")
		// What depends on the commit comes first, so it has to be tried again after it.
		bob.chat.deliveries.reverse()
		try bob.deliver(to: &alice, at: midnight + 1)
		#expect(alice.chat.texts == ["Hi"])
		#expect(alice.chat.stalledSince == midnight + 1)
		#expect(alice.chat.sessions[0].session.peerSeat == session.peerSeat)
		#expect(alice.chat.sessions[0].session.group.peerLeaf == session.group.peerLeaf)

		try alice.refresh(from: bob)
		#expect(alice.chat.texts == ["Hi", "one", "two"])
		#expect(alice.chat.stalledSince == nil)
		#expect(
			alice.chat.sessions[0].session.peerSeat.descriptor
				== bob.member.identity.descriptor)
		#expect(alice.chat.keyChangeNotice == nil)

		// Now the key is known, the next that comes needs no reading.
		var (carol, dave) = try makeAcquaintances()
		try dave.succeed(seed: 3)
		try carol.refresh(from: dave)
		try dave.say("one", takingUp: dave.member.identity)
		try dave.deliver(to: &carol)
		#expect(carol.chat.texts == ["Hi", "one"])
	}

	@Test("A message that comes before the commit it depends on arrives when the commit does")
	func takesMessagesOutOfOrder() throws {
		var (alice, bob) = try makeAcquaintances()
		bob.chat.sessions[0].session.group.prepareCommit(
			movingTo: Data("second key".utf8), with: bob.member.keyPackage.credential)
		let texts = ["one", "two", "three"]
		for text in texts { try bob.say(text) }
		let deliveries = bob.chat.deliveries
		for delivery in deliveries.reversed().dropLast() { try alice.receive(delivery) }
		#expect(alice.chat.texts == ["Hi"])
		#expect(alice.chat.stalledSince == midnight)
		// One that waits is not kept twice.
		try alice.receive(deliveries[1])
		#expect(alice.chat.heldBodies.count == 2)

		try alice.receive(deliveries[0])
		#expect(alice.chat.texts == ["Hi"] + texts.sorted())
		#expect(alice.chat.stalledSince == nil)
		for delivery in deliveries { try alice.receive(delivery) }
		#expect(alice.chat.stalledSince == nil)
	}

	@Test("While a peer's commit waits, this member goes on sending in the session as it was")
	func sendsWhileCommitWaits() throws {
		var (alice, bob) = try makeAcquaintances()
		try bob.succeed(seed: 3)
		try bob.say("one", takingUp: bob.member.identity)
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == ["Hi"])
		#expect(!alice.chat.needsSession)

		try alice.say("Hello?")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hello?", "Hi", "one"])
		try bob.say("two")
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == ["Hello?", "Hi"])
		try alice.refresh(from: bob)
		#expect(alice.chat.texts == ["Hello?", "Hi", "one", "two"])
	}

	@Test(
		"Messages from a key that waits for an endorsement arrive once it is endorsed, and none before"
	)
	func holdsDuringEndorsement() throws {
		var (alice, bob) = try makeAcquaintances(authority: carolDID)
		try bob.succeed(seed: 3)
		try bob.say("before")
		try bob.say("after", takingUp: bob.member.identity)
		guard case .unendorsed = try alice.refresh(from: bob) else {
			Issue.record("The key is endorsed.")
			return
		}
		try bob.deliver(to: &alice)
		try alice.refresh(from: bob)
		#expect(alice.chat.texts == ["Hi", "before"])
		#expect(alice.chat.stalledSince == midnight)
		#expect(!alice.chat.needsSession)
		#expect(throws: ConversationError.noUsableKeyPackage) { try alice.start(with: bob) }

		var records = bob.records()
		records.endorsements = [try endorsement(of: bob)]
		try alice.refresh(from: bob, with: records)
		#expect(alice.chat.texts == ["Hi", "after", "before"])
		#expect(alice.chat.stalledSince == nil)
		#expect(alice.chat.keyChangeNotice == nil)
	}

	@Test(
		"A commit to a key that was succeeded already is taken with the hops of the current key record"
	)
	func resolvesOlderKeys() throws {
		var (alice, bob) = try makeAcquaintances()
		try bob.succeed(seed: 3)
		try bob.say("one", takingUp: bob.member.identity)
		try bob.succeed(seed: 4)
		// This reading tells of both keys, but only the current one is kept.
		try alice.refresh(from: bob)
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == ["Hi"])
		try alice.refresh(from: bob)
		#expect(alice.chat.texts == ["Hi", "one"])
		#expect(!alice.chat.needsSession)
		#expect(alice.chat.sessions[0].session.peerSeat.descriptor.depth == 1)
	}

	@Test("Messages that come before their session is accepted arrive when it is")
	func holdsMessagesBeforeWelcome() throws {
		var (alice, bob) = try makeAcquaintances()
		try alice.start(with: bob)
		let welcome = alice.chat.deliveries.removeFirst()
		try alice.say("one")
		try alice.deliver(to: &bob, at: midnight + 1)
		#expect(bob.chat.stalledSince == midnight + 1)
		try bob.receive(welcome, at: midnight + 1)
		#expect(bob.chat.texts == ["Hi"])
		#expect(bob.chat.stalledSince == midnight + 1)
		try bob.accept(from: alice, at: midnight + 2)
		#expect(bob.chat.texts == ["Hi", "one"])
		#expect(bob.chat.heldBodies.isEmpty)
	}

	@Test(
		"An invalid commit is discarded with its message, this member still sends, and what the peer sends next waits"
	)
	func discardsInvalidCommit() throws {
		var (alice, bob) = try makeAcquaintances()
		let session = alice.chat.sessions[0].session
		try bob.say(
			"bad", takingUp: bob.member.identity, forging: Data("no credential".utf8))
		let bad = try #require(bob.chat.deliveries.first)
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == ["Hi"])
		#expect(alice.chat.heldBodies.isEmpty)
		#expect(alice.chat.sessions[0].session.peerSeat == session.peerSeat)
		#expect(alice.chat.sessions[0].session.group.peerLeaf == session.group.peerLeaf)
		#expect(alice.chat.takenBodies.count == 2)
		try alice.receive(bad)
		#expect(alice.chat.stalledSince == nil)

		try alice.say("Hello?")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts.contains("Hello?"))
		try bob.say("next")
		try bob.deliver(to: &alice, at: midnight + 1)
		#expect(alice.chat.texts == ["Hello?", "Hi"])
		#expect(alice.chat.stalledSince == midnight + 1)
	}

	@Test(
		"What is held is discarded an absence horizon after it came, and a Welcome never waits again"
	)
	func discardsAtHorizon() throws {
		var (alice, bob) = try makeAcquaintances()
		try alice.start(with: bob)
		let welcome = alice.chat.deliveries.removeFirst()
		try bob.receive(welcome)
		bob.chat.receive(
			Data("later".utf8), at: bob.chat.grants.standingGrant, by: bob.scheme(),
			now: midnight)
		bob.chat.discardExpired(now: midnight + 90 * day - 1)
		#expect(bob.chat.stalledSince == midnight)
		#expect(bob.chat.welcomes.count == 1)
		bob.chat.discardExpired(now: midnight + 90 * day)
		#expect(bob.chat.heldBodies.isEmpty)
		#expect(bob.chat.welcomes.isEmpty)
		try bob.receive(welcome)
		#expect(bob.chat.welcomes.isEmpty)
		#expect(bob.chat.heldBodies.isEmpty)
	}

	@Test("Messages are stalled since the oldest that no later session replaces")
	func asksForWayOut() throws {
		var (alice, bob) = try makeAcquaintances()
		func hold(at time: TimeInterval) {
			alice.chat.receive(
				Data("body \(time)".utf8), at: alice.chat.grants.standingGrant,
				by: alice.scheme(), now: midnight + time)
		}
		#expect(alice.chat.stalledSince == nil)
		hold(at: 10)
		hold(at: 20)
		#expect(alice.chat.stalledSince == midnight + 10)
		try alice.start(joinedBy: &bob, at: midnight + 15)
		#expect(alice.chat.stalledSince == midnight + 20)
		try alice.start(joinedBy: &bob, at: midnight + 25)
		#expect(alice.chat.stalledSince == nil)
		#expect(alice.chat.heldBodies.count == 2)
		hold(at: 30)
		#expect(alice.chat.stalledSince == midnight + 30)
	}

	@Test("A Welcome waits while no record holds its KeyPackage, and keeps one that was seen")
	func holdsWelcomeWithoutRecord() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		let replaced = alice.member
		try alice.replaceKeyPackage()
		try alice.deliver(to: &bob)
		#expect(try #require(bob.chat.welcomes.first).needsRecord)
		var isIn = try bob.accept(from: alice)
		#expect(!isIn)
		let pending = try #require(bob.chat.welcomes.first)
		#expect(pending.needsRecord)
		#expect(pending.initiatorKeyPackage == replaced.keyPackage.reference)

		// A record from another repository doesn't count.
		var records = alice.records()
		records.replacedKeyPackages = [
			try #require(
				ReplacedKeyPackageRecord(
					alice.member.identity.keyPackageRecord(
						of: replaced.keyPackage, in: carolDID)))
		]
		try bob.refresh(from: alice, with: records)
		#expect(try #require(bob.chat.welcomes.first).needsRecord)
		records.replacedKeyPackages = [
			try #require(ReplacedKeyPackageRecord(replaced.record))
		]
		try bob.refresh(from: alice, with: records)
		#expect(try !#require(bob.chat.welcomes.first).needsRecord)
		isIn = try bob.accept(from: alice)
		#expect(isIn)
	}

	@Test("A Welcome waits while the peer's key is unusable, unendorsed or stale")
	func holdsWelcomeWithoutKey() throws {
		var (alice, bob) = try makeStrangers(authority: carolDID)
		try bob.refresh(from: alice)
		try alice.succeed(seed: 3)
		try alice.start(with: bob)
		try alice.deliver(to: &bob)
		let id = try #require(bob.chat.welcomes.first).id
		/// Has Bob try to accept with `records`, which are of `founder`, or of Alice.
		func accept(with records: PeerRecords, from founder: Side? = nil) -> Bool {
			bob.chat.accept(
				id, isAdmitted: true, with: records,
				as: [bob.member.identity.descriptor],
				by: bob.scheme(reading: founder ?? alice), now: midnight)
		}

		var records = alice.records()
		records.keys = []
		var isIn = accept(with: records)
		#expect(!isIn)
		isIn = accept(with: alice.records())
		#expect(!isIn)
		#expect(bob.chat.welcomes.map(\.id) == [id])

		// A key of another lineage, no later than the one that Bob has read.
		let other = try Side(
			Member(Identity(seed: Data(repeating: 9, count: 32)), "other"),
			with: bobDID,
			grants: 1...8, standingGrant: 204)
		isIn = accept(with: other.records(), from: other)
		#expect(!isIn)
		guard case .stale = try bob.refresh(from: other) else {
			Issue.record("The key is not stale.")
			return
		}
		#expect(bob.chat.welcomes.map(\.id) == [id])

		records = alice.records()
		records.endorsements = [try endorsement(of: alice)]
		isIn = accept(with: records)
		#expect(isIn)
		#expect(bob.chat.welcomes.isEmpty)
	}
}
