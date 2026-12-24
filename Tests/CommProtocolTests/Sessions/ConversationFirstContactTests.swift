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
		"A founder whose pool is empty is answered through its standing grant, and gives grants once the pool has some",
		arguments: [nil, "one"])
	func foundsWithoutGrants(saying text: String?) throws {
		var (alice, bob) = try makeStrangers()
		alice.pool = GrantPool(relay: "alice.example.com")
		try alice.start(with: bob, saying: text)
		let welcome = try #require(alice.chat.deliveries.first)
		#expect(try welcome.introduction(openedBy: bob)?.grants == [:])
		try alice.deliver(to: &bob)
		try bob.accept(from: alice)
		#expect(bob.chat.texts == [text].compactMap(\.self))

		for answer in ["two", "three"] { try bob.say(answer) }
		let standingGrant = alice.chat.grants.standingGrant
		#expect(
			bob.chat.deliveries.map(\.key) == [standingGrant, standingGrant])
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == [text, "three", "two"].compactMap(\.self))

		alice.pool.add(grants(1...20, host: "alice.example.com"))
		try alice.say("four")
		try alice.deliver(to: &bob)
		try bob.say("five")
		#expect(bob.chat.deliveries.last?.grant != nil)
	}

	@Test(
		"Without grants, a peer that accepts without reading the founder's relay can answer once it has read it"
	)
	func answersOnceRelayIsKnown() throws {
		var (alice, bob) = try makeStrangers()
		alice.pool = GrantPool(relay: "alice.example.com")
		try alice.start(joinedBy: &bob)
		bob.chat.peerRelay = nil
		#expect(throws: ConversationError.unreachable) { try bob.say("one") }
		bob.chat.refresh(
			with: alice.records(), by: bob.scheme(reading: alice), now: midnight)
		try bob.say("one")
		#expect(bob.chat.deliveries.map(\.key) == [alice.chat.grants.standingGrant])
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
		"A Welcome that came to a grant or standing grant says nothing of what the DID mailbox brought, neither when it is disposed of nor while it waits"
	)
	func keepsWhateverHappensAtOtherMailboxes() throws {
		var (alice, bob) = try makeStrangers()
		_ = bob.chat.grants.topUp(from: &bob.pool, now: midnight)
		try alice.start(with: bob)
		let welcome = alice.chat.deliveries.removeFirst()
		try alice.say("one")
		try alice.deliver(to: &bob)
		#expect(bob.chat.heldBodies.count == 1)

		/// Returns the body of a Welcome that anyone could make, which brings `introduction`.
		func makeJunk(_ introduction: Data) throws -> Data {
			try alice.scheme(reading: bob).makeGroup(
				from: alice.member.published, to: bob.member.published,
				introduction: introduction
			).welcome
		}
		func receive(_ body: Data, at key: MailboxKey) {
			bob.chat.receive(
				body, through: .mailbox(key), by: bob.scheme(), now: midnight)
		}
		let standingGrant = bob.chat.grants.standingGrant
		let readable = try StrictCBOR.encode(sampleIntroduction)
		receive(try makeJunk(readable), at: MailboxKey(number: 101))
		receive(try makeJunk(Data("garbage".utf8)), at: standingGrant)
		#expect(bob.chat.welcomes.isEmpty)
		#expect(bob.chat.heldBodies.count == 1)
		receive(try makeJunk(readable), at: standingGrant)
		bob.chat.decline(try #require(bob.chat.welcomes.first))
		#expect(bob.chat.heldBodies.count == 1)

		var other = bob
		try bob.receive(welcome)
		try bob.accept(from: alice)
		#expect(bob.chat.texts == ["one"])

		other.chat.receive(
			try makeJunk(readable), through: .mailbox(standingGrant),
			by: other.scheme(), now: midnight)
		try other.receive(welcome)
		#expect(other.chat.welcomes.count == 2)
		other.chat.decline(try #require(other.chat.welcomes.last))
		#expect(other.chat.welcomes.count == 1)
		#expect(other.chat.heldBodies.isEmpty)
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
		var (alice, bob) = try makeStrangers()
		let first = try alice.start(with: bob, saying: "one")
		let references = [
			try #require(first), try alice.say("two"), try alice.say("three"),
		]
		#expect(references.map(alice.chat.deliveryState) == [.sent, .sent, .sent])
		#expect(alice.chat.messages.message(named: references[0])?.latest.text == "one")
		#expect(alice.chat.deliveries.map(\.key) == [nil, nil, nil])
		#expect(alice.chat.deliveries.compactMap(\.body).count == 2)
		#expect(try alice.chat.deliveries.compactMap { try $0.frame?.seq } == [2, 3])
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts.isEmpty)

		try bob.accept(from: alice)
		let writes = bob.chat.messages.all.map(\.latest).sorted()
		#expect(writes.map(\.text) == ["one", "two", "three"])
		#expect(writes.map(\.reference) == references)
		#expect(bob.chat.received.view(of: 0)?.highest == 3)
		#expect(bob.chat.received.view(of: 0)?.holeCount == 0)
		try bob.say("Hi")
		try bob.deliver(to: &alice)
		#expect(
			references.map(alice.chat.deliveryState) == [
				.delivered, .delivered, .delivered,
			])

		(alice, bob) = try makeStrangers()
		#expect(try alice.start(with: bob) == nil)
		let welcome = try #require(alice.chat.deliveries.first)
		let introduction = try #require(try welcome.introduction(openedBy: bob))
		#expect(introduction.firstFrame == nil)
		#expect(alice.chat.sent.lastSeq == 0)
	}

	@Test(
		"Two members that found sessions at once, each with a first message, both have both, and both are acknowledged"
	)
	func bringsFirstMessagesInGlare() throws {
		var (alice, bob) = try makeStrangers()
		let alices = try #require(try alice.start(with: bob, saying: "one"))
		let bobs = try #require(try bob.start(with: alice, saying: "two"))
		for (side, other) in [(alice, bob), (bob, alice)] {
			let introduction = try side.chat.deliveries[0].introduction(openedBy: other)
			let encoded = try #require(introduction?.firstFrame)
			let frame = try StrictCBOR.decode(CohortEnvelope.self, from: encoded)
			#expect(frame.seq == 1)
			#expect(frame.grants == [:])
			#expect(introduction?.grants.values.map(\.grants.count) == [8])
		}
		try alice.deliver(to: &bob)
		try bob.deliver(to: &alice)
		try alice.accept(from: bob)
		try bob.accept(from: alice)
		for (side, other) in [(alice, UInt64(1)), (bob, 0)] {
			#expect(side.chat.texts == ["one", "two"])
			#expect(side.chat.received.view(of: other)?.highest == 1)
			#expect(side.chat.received.view(of: other)?.holeCount == 0)
		}

		try alice.say("three")
		try bob.say("four")
		#expect(try alice.chat.deliveries.last?.frame?.grants == [:])
		#expect(try bob.chat.deliveries.last?.frame?.grants == [:])
		try alice.deliver(to: &bob)
		try bob.deliver(to: &alice)
		#expect(alice.chat.deliveryState(of: alices) == .delivered)
		#expect(bob.chat.deliveryState(of: bobs) == .delivered)
	}

	@Test("A first message can be sent through a standing grant and in a thread")
	func bringsFirstMessageToAcquaintance() throws {
		var (alice, bob) = try makeAcquaintances()
		let hi = try #require(bob.chat.messages.all.first).latest.reference
		#expect(bob.chat.deliveryState(of: hi) == .sent)
		let thread = try #require(ThreadID(Data(repeating: 7, count: 16)))
		let reference = try #require(
			try alice.start(with: bob, saying: "one", in: thread))
		#expect(alice.chat.deliveries.map(\.key) == [bob.chat.grants.standingGrant])
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi"])
		try bob.accept(from: alice)
		for side in [alice, bob] {
			let message = side.chat.messages.message(named: reference)
			#expect(message?.latest.text == "one")
			#expect(message?.latest.thread == thread)
		}
		// It acknowledges what came in the session before.
		#expect(bob.chat.deliveryState(of: hi) == .delivered)
	}

	@Test("A first frame that doesn't parse shows nothing, and its session is accepted")
	func acceptsUnreadableFirstFrame() throws {
		let garbage = Data("garbage".utf8)
		let frames =
			[
				(garbage, nil), (Data(), nil),
				(
					try StrictCBOR.encode(
						CohortEnvelope(seq: 1, content: garbage)), 1
				),
			] as [(Data, UInt64?)]
		for (firstFrame, highest) in frames {
			var (alice, bob) = try makeStrangers()
			let introduction = Introduction(
				grants: [1: Supply(grants(1...2))],
				standingGrant: alice.chat.grants.standingGrant,
				firstFrame: firstFrame)
			let (_, welcome) = try alice.scheme(reading: bob).makeGroup(
				from: alice.member.published, to: bob.member.published,
				introduction: StrictCBOR.encode(introduction))
			bob.chat.receive(
				welcome, through: .didMailbox(isAdmitted: true), by: bob.scheme(),
				now: midnight)
			let pending = try #require(bob.chat.welcomes.first)
			#expect(
				bob.chat.firstMessage(
					of: pending, isAdmitted: true, with: alice.records(),
					as: [bob.member.identity.descriptor],
					by: bob.scheme(reading: alice), now: midnight) == nil)
			let isIn = try bob.accept(from: alice)
			#expect(isIn)
			#expect(!bob.needsSession)
			#expect(bob.chat.texts.isEmpty)
			#expect(bob.chat.doubtfulWrites.isEmpty)
			#expect(bob.chat.received.view(of: 0)?.highest == highest)
			try bob.say("Hi")
			#expect(bob.chat.deliveries.last?.grant != nil)
		}
	}

	@Test(
		"The first message of a Welcome that is declined or refused is never in the conversation"
	)
	func hidesDeclinedFirstMessage() throws {
		let fates: KeyValuePairs<String, (inout Side, inout Side) throws -> Void> = [
			"declined": { alice, bob in
				try alice.deliver(to: &bob)
				bob.chat.decline(try #require(bob.chat.welcomes.first))
			},
			"refused": { alice, bob in
				try alice.deliver(to: &bob)
				bob.chat.accept(
					try #require(bob.chat.welcomes.first), isAdmitted: false,
					with: alice.records(), as: [bob.member.identity.descriptor],
					by: bob.scheme(reading: alice), now: midnight)
			},
			"too late to deliver": { alice, _ in
				alice.chat.discardExpired(now: midnight + day + 1)
				#expect(alice.chat.deliveries.isEmpty)
			},
		]
		for (fate, settle) in fates {
			let name = Comment(rawValue: fate)
			var (alice, bob) = try makeStrangers()
			let reference = try #require(try alice.start(with: bob, saying: "one"))
			try settle(&alice, &bob)
			#expect(bob.chat.welcomes.isEmpty, name)
			#expect(bob.chat.texts.isEmpty, name)
			#expect(bob.chat.doubtfulWrites.isEmpty, name)
			#expect(bob.needsSession, name)

			// Its sender learns that it is missing from the answer to a later one.
			try alice.start(with: bob, saying: "two")
			try alice.deliver(to: &bob)
			try bob.accept(from: alice)
			#expect(bob.chat.texts == ["two"], name)
			#expect(alice.chat.deliveryState(of: reference) == .sent, name)
			try bob.say("Hi")
			try bob.deliver(to: &alice)
			#expect(alice.chat.deliveryState(of: reference) == .notDelivered, name)
		}
	}

	@Test(
		"A first message can be shown before accepting only while the Welcome could be accepted, and showing it changes nothing"
	)
	func showsFirstMessage() throws {
		/// Returns what `side` can show of its oldest pending Welcome, or of `welcome`, and checks
		/// that asking changes nothing.
		func shown(
			to side: Side, _ welcome: PendingWelcome? = nil, isAdmitted: Bool = true,
			from other: Side, with records: PeerRecords? = nil
		) throws -> Write? {
			let before = try side.chat.snapshot
			let write = side.chat.firstMessage(
				of: try welcome ?? #require(side.chat.welcomes.first),
				isAdmitted: isAdmitted, with: records ?? other.records(),
				as: side.members.map(\.identity.descriptor),
				by: side.scheme(reading: other), now: midnight)
			#expect(try side.chat.snapshot == before)
			return write
		}

		var (alice, bob) = try makeStrangers()
		let reference = try alice.start(with: bob, saying: "one")
		try alice.say("two")
		try alice.deliver(to: &bob)
		let write = try #require(try shown(to: bob, from: alice))
		#expect(write.reference == reference)
		#expect(write.text == "one")
		#expect(write.author == aliceDID)
		#expect(try shown(to: bob, isAdmitted: false, from: alice) == nil)

		var records = alice.records()
		records.keyPackages = []
		#expect(try shown(to: bob, from: alice, with: records) == nil)
		// A KeyPackage record in the peer's repository that the peer's identity key didn't sign.
		records.keyPackages = [
			try Identity(seed: Data(repeating: 9, count: 32)).keyPackageRecord(
				of: alice.member.keyPackage, relay: "alice.example.com")
		]
		#expect(try shown(to: bob, from: alice, with: records) == nil)
		records = alice.records()
		records.keys = []
		#expect(try shown(to: bob, from: alice, with: records) == nil)

		let pending = try #require(bob.chat.welcomes.first)
		try bob.accept(from: alice)
		#expect(bob.chat.messages.message(named: write.reference)?.latest == write)
		#expect(try shown(to: bob, pending, from: alice) == nil)

		// A Welcome without one, and one through the standing grant whatever the policy.
		try bob.say("Hi")
		try bob.deliver(to: &alice)
		try alice.start(with: bob)
		try alice.deliver(to: &bob)
		#expect(try shown(to: bob, from: alice) == nil)
		bob.chat.decline(try #require(bob.chat.welcomes.first))
		try alice.start(with: bob, saying: "three")
		try alice.deliver(to: &bob)
		#expect(try shown(to: bob, isAdmitted: false, from: alice)?.text == "three")

		(alice, bob) = try makeStrangers(authority: carolDID)
		try bob.refresh(from: alice)
		try alice.succeed(seed: 3)
		try alice.start(with: bob, saying: "one")
		try alice.deliver(to: &bob)
		#expect(try shown(to: bob, from: alice) == nil)
		records = alice.records()
		records.endorsements = [try endorsement(of: alice)]
		#expect(try shown(to: bob, from: alice, with: records)?.text == "one")

		// The user has to see the notice of the change with it, which only `refresh` can set.
		(alice, bob) = try makeAcquaintances()
		try alice.startLineage(seed: 3, standingGrant: 203)
		try alice.start(with: bob, saying: "one")
		try alice.deliver(to: &bob)
		#expect(try shown(to: bob, from: alice) == nil)
		try bob.refresh(from: alice)
		#expect(bob.chat.keyChangeNotice != nil)
		#expect(try shown(to: bob, from: alice)?.text == "one")
	}

	@Test(
		"A first message that is the first news of a discontinuous change is in the new stream, not doubtful"
	)
	func bringsFirstMessageWithNewKey() throws {
		var (alice, bob) = try makeAcquaintances()
		try alice.startLineage(seed: 3, standingGrant: 203)
		let reference = try #require(try alice.start(with: bob, saying: "one"))
		try alice.deliver(to: &bob)
		try bob.accept(from: alice)
		#expect(bob.chat.keyChangeNotice != nil)
		#expect(bob.chat.texts == ["Hi", "one"])
		#expect(bob.chat.doubtfulWrites.isEmpty)
		#expect(bob.chat.received.view(of: 0)?.ordinal == 1)
		#expect(bob.chat.received.view(of: 0)?.highest == 1)

		try bob.say("Hi again")
		try bob.deliver(to: &alice)
		#expect(alice.chat.deliveryState(of: reference) == .delivered)
	}
}
