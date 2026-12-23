import Foundation
import Testing

@testable import CommProtocol

@Suite("Writing before the first answer")
struct ConversationFirstContactTests {
	/// How what the founder sends reaches the peer.
	enum Arrival: CaseIterable {
		case afterWelcome, beforeWelcome, twice
	}

	// MARK: Through the DID mailbox

	@Test(
		"What the founder writes before any answer arrives once the peer accepts, in order and acknowledged",
		arguments: Arrival.allCases)
	func writesBeforeAnswer(_ arrival: Arrival) throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		let welcome = alice.chat.deliveries.removeFirst()
		let texts = ["one", "two", "three"]
		let references = try texts.map { try alice.say($0) }
		let messages = alice.chat.deliveries
		#expect(messages.compactMap(\.body).count == 3)
		#expect(messages.allSatisfy { $0.key == nil })

		if arrival != .afterWelcome {
			for message in messages.reversed() { try bob.receive(message) }
			#expect(bob.chat.texts.isEmpty)
			#expect(bob.chat.heldBodies.count == 3)
		}
		try bob.receive(welcome)
		try bob.accept(from: alice)
		if arrival != .beforeWelcome {
			for message in messages { try bob.receive(message) }
		}
		#expect(bob.chat.messages.all.map(\.latest).sorted().map(\.text) == texts)
		#expect(bob.chat.heldBodies.isEmpty)
		#expect(bob.chat.received.view(of: 0)?.holeCount == 0)

		try bob.say("Hi")
		try bob.deliver(to: &alice)
		#expect(
			references.map(alice.chat.deliveryState) == [
				.delivered, .delivered, .delivered,
			])
	}

	@Test(
		"Messages take the DID mailbox only until the peer's first grants or standing grant arrive"
	)
	func leavesDIDMailbox() throws {
		for hasGrants in [true, false] {
			var (alice, bob) = try makeStrangers()
			if !hasGrants { bob.pool = GrantPool(relay: "bob.example.com") }
			try alice.start(with: bob)
			try alice.say("one")
			try alice.say("two")
			#expect(alice.chat.deliveries.map(\.key) == [nil, nil, nil])
			try alice.deliver(to: &bob)
			try bob.accept(from: alice)
			try bob.say("Hi")
			#expect(bob.chat.deliveries.allSatisfy { $0.grant != nil })
			try bob.deliver(to: &alice)

			for number in 1...9 { try alice.say("\(number)") }
			#expect(
				alice.chat.deliveries.compactMap(\.grant).count
					== (hasGrants ? 8 : 0))
			#expect(alice.chat.deliveries.allSatisfy { $0.key != nil })
			#expect(alice.chat.deliveries.last?.key == bob.chat.grants.standingGrant)
			try alice.deliver(to: &bob)
			#expect(bob.chat.texts.count == 12)
		}
	}

	@Test(
		"A message at the DID mailbox of a peer that isn't admitted is ignored, though its session would open it, and one at the standing grant is not"
	)
	func enforcesPolicy() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(joinedBy: &bob)
		try alice.say("one")
		let message = alice.chat.deliveries.removeLast()
		let body = try #require(message.body)
		#expect(message.key == nil)

		let before = bob
		bob.chat.receive(
			body, through: .didMailbox(isAdmitted: false), by: bob.scheme(),
			now: midnight)
		#expect(try bob.chat.snapshot == before.chat.snapshot)
		// One that no session opens isn't kept to wait either, nor at a predecessor's grant.
		for route in [DeliveryRoute.didMailbox(isAdmitted: false), .predecessorGrant] {
			bob.chat.receive(
				Data("later".utf8), through: route, by: bob.scheme(), now: midnight)
			#expect(try bob.chat.snapshot == before.chat.snapshot)
		}

		var other = bob
		try other.receive(message.redirected(to: bob.chat.grants.standingGrant))
		#expect(other.chat.texts == ["one"])
		other = bob
		other.chat.receive(
			body, through: .predecessorGrant, by: other.scheme(), now: midnight)
		#expect(other.chat.texts == ["one"])
		try bob.receive(message)
		#expect(bob.chat.texts == ["one"])
	}

	@Test(
		"Once a Welcome is declined, refused, not admitted or expired and none waits, nothing the DID mailbox brought for it stays"
	)
	func discardsWithWelcome() throws {
		let ways: KeyValuePairs<String, (inout Side, Side, Delivery) throws -> Void> = [
			"declined": { bob, _, welcome in
				try bob.receive(welcome)
				bob.chat.decline(try #require(bob.chat.welcomes.first))
			},
			"refused": { bob, alice, welcome in
				try bob.receive(welcome)
				bob.chat.accept(
					try #require(bob.chat.welcomes.first), isAdmitted: false,
					with: alice.records(), as: [bob.member.identity.descriptor],
					by: bob.scheme(reading: alice), now: midnight)
			},
			"not admitted": { bob, _, welcome in
				bob.chat.receive(
					try #require(welcome.welcomeBody),
					through: .didMailbox(isAdmitted: false), by: bob.scheme(),
					now: midnight)
			},
			"with an unreadable introduction": { bob, alice, _ in
				let (_, body) = try alice.scheme(reading: bob).makeGroup(
					from: alice.member.published, to: bob.member.published,
					introduction: Data("garbage".utf8))
				bob.chat.receive(
					body, through: .didMailbox(isAdmitted: true),
					by: bob.scheme(), now: midnight)
			},
			"expired": { bob, _, welcome in
				try bob.receive(welcome)
				bob.chat.discardExpired(now: midnight + 90 * day)
			},
		]
		for (way, dispose) in ways {
			for wasInSession in [false, true] {
				let name = Comment(
					rawValue: "\(way), was in a session: \(wasInSession)")
				var (alice, bob) = try makeStrangers()
				if wasInSession {
					try alice.start(joinedBy: &bob)
					try alice.startLineage(seed: 3, standingGrant: 203)
					try bob.refresh(from: alice)
				}
				try alice.start(with: bob)
				let welcome = alice.chat.deliveries.removeFirst()
				try alice.say("one")
				try alice.deliver(to: &bob, at: midnight + 1)
				let key = bob.chat.grants.standingGrant
				bob.chat.receive(
					Data("later".utf8), through: .mailbox(key),
					by: bob.scheme(),
					now: midnight + 1)
				#expect(bob.chat.heldBodies.map(\.key) == [nil, key], name)

				try dispose(&bob, alice, welcome)
				#expect(bob.chat.welcomes.isEmpty, name)
				#expect(bob.chat.heldBodies.map(\.key) == [key], name)
				#expect(bob.chat.texts.isEmpty, name)
			}
		}

		// One that comes again was disposed of before, and what came since may be for another.
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		let declined = alice.chat.deliveries.removeFirst()
		try bob.receive(declined)
		bob.chat.decline(try #require(bob.chat.welcomes.first))
		try alice.start(with: bob)
		let welcome = alice.chat.deliveries.removeFirst()
		try alice.say("one")
		try alice.deliver(to: &bob)
		try bob.receive(declined)
		try bob.receive(welcome)
		try bob.accept(from: alice)
		#expect(bob.chat.texts == ["one"])
	}

	@Test(
		"While another Welcome waits, what the DID mailbox brought stays, and arrives when that is accepted"
	)
	func keepsForOtherWelcome() throws {
		for isDeclined in [true, false] {
			var (alice, bob) = try makeStrangers()
			try alice.start(with: bob)
			try alice.start(with: bob)
			try alice.say("one")
			try alice.deliver(to: &bob)
			#expect(bob.chat.welcomes.count == 2)
			let other = try #require(bob.chat.welcomes.first)
			if isDeclined {
				bob.chat.decline(other)
			} else {
				bob.chat.accept(
					other, isAdmitted: false, with: alice.records(),
					as: [bob.member.identity.descriptor],
					by: bob.scheme(reading: alice), now: midnight)
			}
			#expect(bob.chat.welcomes.count == 1)
			#expect(bob.chat.texts.isEmpty)
			try bob.accept(from: alice)
			#expect(bob.chat.texts == ["one"])
		}
	}

	@Test(
		"While this member is in a session, a commit from the DID mailbox that waits for a key and the message behind it stay when another Welcome is declined"
	)
	func keepsForSession() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(joinedBy: &bob)
		try alice.succeed(seed: 3)
		try alice.say("one", takingUp: alice.member.identity)
		try alice.say("two")
		try alice.start(with: bob)
		#expect(alice.chat.deliveries.map(\.key) == [nil, nil, nil])
		try alice.deliver(to: &bob)
		#expect(bob.chat.heldBodies.count == 2)
		bob.chat.decline(try #require(bob.chat.welcomes.first))
		#expect(bob.chat.texts.isEmpty)
		try bob.refresh(from: alice)
		#expect(bob.chat.texts == ["one", "two"])
	}

	@Test(
		"What the DID mailbox brought stalls nothing before this member is in a session, and does after"
	)
	func stallsOnlyInSession() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		let welcome = alice.chat.deliveries.removeFirst()
		try alice.say("one")
		try alice.deliver(to: &bob)
		#expect(bob.chat.heldBodies.count == 1)
		#expect(bob.chat.stalledSince == nil)

		try bob.receive(welcome)
		try bob.accept(from: alice)
		try alice.succeed(seed: 3)
		try alice.say("two", takingUp: alice.member.identity)
		try alice.deliver(to: &bob, at: midnight + 1)
		#expect(bob.chat.texts == ["one"])
		#expect(bob.chat.stalledSince == midnight + 1)

		// Its session is over once the peer's key changed, and then it waits for no session.
		try alice.publishLineage(seed: 4)
		try bob.refresh(from: alice, at: midnight + 1)
		#expect(bob.chat.heldBodies.count == 1)
		#expect(bob.chat.stalledSince == nil)
	}

	// MARK: In the Welcome

	@Test(
		"A first message in the Welcome arrives with the session, counts as the founder's first frame, and is acknowledged"
	)
	func bringsFirstMessage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Two members that found sessions at once, each with a first message, both have both, and both are acknowledged"
	)
	func bringsFirstMessagesInGlare() throws {
		Issue.record("unimplemented")
	}

	@Test("A first message can be sent through a standing grant and in a thread")
	func bringsFirstMessageToAcquaintance() throws {
		Issue.record("unimplemented")
	}

	@Test("A first frame that doesn't parse shows nothing, and its session is accepted")
	func acceptsUnreadableFirstFrame() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The first message of a Welcome that is declined or refused is never in the conversation"
	)
	func hidesDeclinedFirstMessage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A first message can be shown before accepting only while the Welcome could be accepted, and showing it changes nothing"
	)
	func showsFirstMessage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A first message that is the first news of a discontinuous change is in the new stream, not doubtful"
	)
	func bringsFirstMessageWithNewKey() throws {
		Issue.record("unimplemented")
	}
}
