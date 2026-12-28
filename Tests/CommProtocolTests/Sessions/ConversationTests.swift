import Foundation
import Testing

@testable import CommProtocol

@Suite("Talking in one session")
struct ConversationTests {
	@Test("A founder and the peer that accepts exchange messages in the session")
	func foundsAndAnswers() throws {
		var (alice, bob) = try makeStrangers()
		#expect(alice.chat.needsSession)
		#expect(bob.chat.needsSession)

		try alice.start(with: bob)
		#expect(!alice.chat.needsSession)
		try alice.deliver(to: &bob)
		#expect(bob.chat.welcomes.count == 1)
		#expect(bob.chat.needsSession)
		let isAccepted = try bob.accept(from: alice)
		#expect(isAccepted)
		#expect(bob.chat.welcomes.isEmpty)
		#expect(!bob.chat.needsSession)

		try bob.say("Hi")
		#expect(bob.chat.texts == ["Hi"])
		try bob.deliver(to: &alice)
		let received = try #require(alice.chat.messages.all.first)
		#expect(received.latest.author == bobDID)
		#expect(received.latest.text == "Hi")

		try alice.say("Hi, Bob")
		try alice.deliver(to: &bob)
		#expect(alice.chat.texts == ["Hi", "Hi, Bob"])
		#expect(bob.chat.texts == ["Hi", "Hi, Bob"])
		#expect(alice.chat.deliveries.isEmpty)
		for (side, other) in [(alice, bob), (bob, alice)] {
			#expect(side.chat.sessions.count == 1)
			#expect(side.chat.pin?.descriptor == other.member.identity.descriptor)
		}
	}

	@Test("A conversation goes on the same if it is stored and restored after every call")
	func resumesFromStorage() throws {
		/// Lets the two talk, and returns what they then have.
		func talk(storing formats: [Bool]) throws -> [[String]] {
			var (alice, bob) = try makeStrangers()
			alice.stores = formats
			bob.stores = formats
			try alice.start(with: bob)
			try alice.deliver(to: &bob)
			try bob.accept(from: alice)
			try bob.say("Hi")
			try bob.deliver(to: &alice)
			try alice.say("Hi, Bob")
			let lost = try alice.say("Hello?")
			alice.chat.deliveries.removeLast()
			try alice.say("Bye")
			try alice.deliver(to: &bob)
			try bob.say("Bye")
			try bob.deliver(to: &alice)
			#expect(alice.chat.deliveryState(of: lost) == .notDelivered)
			return [alice, bob].map { side in
				side.chat.texts
					+ side.chat.deliveryStates.values.map(\.rawValue).sorted()
					+ [
						"\(side.chat.sent.lastSeq)",
						"\(side.chat.takenBodies.count)",
					]
			}
		}

		let expected = try talk(storing: [false, false])
		#expect(try talk(storing: [true, false]) == expected)
		#expect(try talk(storing: [false, true]) == expected)
	}

	@Test("A conversation is with another DID, and takes no pin but that DID's")
	func createsForTwo() throws {
		let (alice, bob) = try makeStrangers()
		let own = alice.member.identity.descriptor
		func pin(of side: Side, _ did: DID) throws -> Pin {
			try #require(
				KeyRecordReading(
					of: did, from: [side.keyRecord], comparedWith: nil)?
					.acceptedPin)
		}
		func make(with peer: DID, pin: Pin?) -> Conversation<InMemoryGroup>? {
			Conversation(
				as: own, with: peer, standingGrant: MailboxKey(number: 1), pin: pin)
		}

		let bobPin = try pin(of: bob, bobDID)
		let chat = try #require(make(with: bobDID, pin: bobPin))
		#expect(chat.peer == bobDID)
		#expect(chat.pin == bobPin)
		#expect(chat.grants.standingGrant == MailboxKey(number: 1))
		#expect(make(with: bobDID, pin: nil)?.pin == nil)
		#expect(make(with: aliceDID, pin: nil) == nil)
		#expect(make(with: bobDID, pin: try pin(of: alice, aliceDID)) == nil)
	}

	@Test("A call that throws changes neither the conversation nor the pool")
	func throwsWithoutChange() throws {
		/// Expects `call` to throw `error`, or any error if it is `nil`, and to change nothing.
		func expectNoChange(
			_ side: Side, _ error: ConversationError?,
			by call: (inout Side) throws -> Void
		) throws {
			var changed = side
			do {
				try call(&changed)
				Issue.record("Nothing was thrown.")
			} catch let thrown {
				#expect(error == nil || thrown as? ConversationError == error)
			}
			#expect(try changed.chat.snapshot == side.chat.snapshot)
			#expect(
				changed.pool.shortfall(below: 60, now: midnight)
					== side.pool.shortfall(below: 60, now: midnight))
		}
		func start(
			_ side: inout Side, with records: PeerRecords, as own: Member? = nil,
			by scheme: InMemoryScheme
		) throws {
			try side.chat.startSession(
				with: records, from: (own ?? side.member).published,
				drawingOn: &side.pool, by: scheme, now: midnight)
		}

		let (alice, bob) = try makeStrangers()
		let scheme = alice.scheme(reading: bob)
		let withoutKey = PeerRecords(
			keys: [], keyPackages: [bob.member.record], readAt: midnight)
		let withoutKeyPackage = PeerRecords(keys: [bob.keyRecord], readAt: midnight)
		for records in [withoutKey, withoutKeyPackage] {
			try expectNoChange(alice, .noUsableKeyPackage) {
				try start(&$0, with: records, by: scheme)
			}
		}
		let other = try Member(
			Identity(seed: Data(repeating: 9, count: 32)), "other lineage")
		try expectNoChange(alice, .noUsableKeyPackage) {
			try start(&$0, with: bob.records(), as: other, by: scheme)
		}
		var poor = alice
		poor.pool = GrantPool(relay: "alice.example.com")
		try expectNoChange(poor, .noGrants) {
			try start(&$0, with: bob.records(), by: scheme)
		}
		var keyless = scheme
		keyless.held = []
		try expectNoChange(alice, nil) {
			try start(&$0, with: bob.records(), by: keyless)
		}

		try expectNoChange(alice, .noSession) { try $0.say("Hi") }
		var founder = alice
		try founder.start(with: bob)
		try expectNoChange(founder, .unreachable) { try $0.say("Hi") }
	}

	@Test("The founder can send at first contact only once the peer has written")
	func waitsForFirstAnswer() throws {
		var (alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		try alice.deliver(to: &bob)
		#expect(throws: ConversationError.unreachable) { try alice.say("Hi") }

		try bob.accept(from: alice)
		#expect(throws: ConversationError.unreachable) { try alice.say("Hi") }
		try bob.say("Hello")
		try bob.deliver(to: &alice)
		try alice.say("Hi")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hello", "Hi"])
	}

	@Test(
		"A message is delivered once an answer acknowledges it, and not delivered if one marks it missing"
	)
	func reportsDelivery() throws {
		var (alice, bob) = try makeAcquaintances()
		let references = try ["one", "two", "three"].map { try alice.say($0) }
		func states(_ side: Side) -> [DeliveryState?] {
			references.map { side.chat.deliveryState(of: $0) }
		}
		#expect(states(alice) == [.sent, .sent, .sent])
		let late = alice.chat.deliveries.remove(at: 1)
		try alice.deliver(to: &bob)
		#expect(states(alice) == [.sent, .sent, .sent])

		try bob.say("Which?")
		try bob.deliver(to: &alice)
		#expect(states(alice) == [.delivered, .notDelivered, .delivered])
		#expect(states(bob) == [nil, nil, nil])

		try bob.receive(late)
		try bob.say("That one")
		try bob.deliver(to: &alice)
		#expect(states(alice) == [.delivered, .delivered, .delivered])
	}

	@Test("A body that a relay hands out twice is taken once and stalls nothing")
	func takesRepeatedBodyOnce() throws {
		var (alice, bob) = try makeAcquaintances()
		try alice.say("one")
		let delivery = try #require(alice.chat.deliveries.first)
		try bob.receive(delivery)
		#expect(bob.chat.texts == ["Hi", "one"])

		let once = bob
		bob.chat.receive(
			try #require(delivery.body), at: try #require(delivery.key),
			by: bob.scheme(),
			now: midnight)
		#expect(try bob.chat.snapshot == once.chat.snapshot)
		#expect(bob.chat.stalledSince == nil)
	}

	@Test("A frame or a content that doesn't parse shows nothing, and later messages arrive")
	func ignoresUnreadableFrame() throws {
		var (alice, bob) = try makeAcquaintances()
		let key = bob.chat.grants.standingGrant
		/// Has Bob receive `frame` from Alice.
		func deliver(_ frame: Data) throws {
			let body = try alice.chat.sessions[0].session.group.protect(frame)
			try bob.receive(.message(body, to: .standingGrant(key)))
		}

		try deliver(Data("garbage".utf8))
		let (seq, _) = alice.chat.sent.takeNextFrame(
			writing: try #require(MessageRef(Data([0, 1]) + Data(count: 32))),
			toSeats: [1: bob.member.identity.descriptor.lineageID],
			acknowledging: StreamBook())
		try deliver(
			StrictCBOR.encode(CohortEnvelope(seq: seq, content: Data("garbage".utf8))))
		#expect(bob.chat.texts == ["Hi"])
		#expect(bob.chat.doubtfulWrites.isEmpty)
		#expect(bob.chat.stalledSince == nil)

		let reference = try alice.say("one")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "one"])
		try bob.say("two")
		try bob.deliver(to: &alice)
		#expect(alice.chat.deliveryState(of: reference) == .delivered)
		#expect(bob.chat.received.view(of: 0)?.holeCount == 0)
	}

	@Test("A message is in the thread of its latest write")
	func labelsThreads() throws {
		var (alice, bob) = try makeAcquaintances()
		let thread = try #require(ThreadID(Data(repeating: 7, count: 16)))
		let first = try alice.say("one")
		let second = try alice.say("two", in: thread)
		try alice.deliver(to: &bob)
		for side in [alice, bob] {
			#expect(side.chat.messages.message(named: first)?.latest.thread == nil)
			#expect(side.chat.messages.message(named: second)?.latest.thread == thread)
		}

		try alice.say("one, edited", in: thread, replacing: first)
		try alice.say("two, edited", replacing: second)
		try alice.deliver(to: &bob)
		for side in [alice, bob] {
			let messages = side.chat.messages
			#expect(side.chat.texts == ["Hi", "one, edited", "two, edited"])
			#expect(messages.message(named: first)?.latest.thread == thread)
			#expect(try #require(messages.message(named: second)).latest.thread == nil)
		}
	}

	@Test(
		"Messages go to the peer's grants, soonest-expiring first, and the peer's supply is topped up as it is spent"
	)
	func spendsAndTopsUpGrants() throws {
		var (alice, bob) = try makeStrangers()
		bob.pool = GrantPool(relay: "bob.example.com")
		bob.pool.add(
			grants(101...104, host: "bob.example.com", mintedAt: midnight + day)
				+ grants(105...140, host: "bob.example.com"))
		bob.pool.add(grants(141...144, host: "bob.example.com", mintedAt: midnight - day))
		try alice.start(with: bob)
		try alice.deliver(to: &bob)
		try bob.accept(from: alice)
		try bob.say("Hi")
		try bob.deliver(to: &alice)

		for number in 1...4 { try alice.say("\(number)") }
		let used = alice.chat.deliveries.compactMap(\.grant)
		#expect(Set(used.map(\.key)) == Set((UInt8(141)...144).map(MailboxKey.init)))
		try alice.deliver(to: &bob)
		try bob.say("Half are left")
		#expect(try bob.chat.deliveries.last?.frame?.grants == [:])

		try alice.say("5")
		#expect(try #require(alice.chat.deliveries.last?.grant).expiry > used[0].expiry)
		try alice.deliver(to: &bob)
		try bob.say("Three are left")
		#expect(try bob.chat.deliveries.last?.frame?.grants[0]?.grants.count == 5)
		try bob.deliver(to: &alice)
		for number in 1...8 { try alice.say("Again \(number)") }
		#expect(alice.chat.deliveries.compactMap(\.grant).count == 8)
	}

	@Test(
		"With no grant left, a message goes through the standing grant, and the answer brings new grants"
	)
	func fallsBackToStandingGrant() throws {
		var (alice, bob) = try makeAcquaintances()
		for number in 1...8 { try alice.say("Lost \(number)") }
		#expect(alice.chat.deliveries.allSatisfy { $0.grant != nil })
		alice.chat.deliveries = []
		try alice.say("Hello?")
		#expect(alice.chat.deliveries.last?.key == bob.chat.grants.standingGrant)
		#expect(alice.chat.deliveries.last?.grant == nil)
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hello?", "Hi"])

		try bob.say("Here")
		try bob.deliver(to: &alice)
		for number in 1...8 { try alice.say("\(number)") }
		#expect(alice.chat.deliveries.allSatisfy { $0.grant != nil })

		// A standing grant names no relay.
		alice.chat.peerRelay = nil
		#expect(throws: ConversationError.unreachable) { try alice.say("Hello?") }
		alice.chat.refresh(
			with: bob.records(), by: alice.scheme(reading: bob), now: midnight)
		#expect(alice.chat.peerRelay == "bob.example.com")
		try alice.say("Hello?")

		// A body that no session opens tells nothing of what Alice has left.
		let bobs = bob.chat.grants.standingGrant
		bob.chat.receive(Data("later".utf8), at: bobs, by: bob.scheme(), now: midnight)
		#expect(bob.chat.stalledSince != nil)
		try bob.say("Here")
		#expect(try bob.chat.deliveries.last?.frame?.grants == [:])
	}

	@Test(
		"A standing grant is sent until the peer has joined with it or acknowledged it, and a replaced one is used no more"
	)
	func repeatsStandingGrant() throws {
		/// Returns the standing grant in the next frame that `side` sends.
		func carried(by side: inout Side) throws -> MailboxKey? {
			try side.say("Message \(side.chat.sent.lastSeq)")
			return try side.chat.deliveries.last?.frame?.standingGrant
		}
		var (alice, bob) = try makeAcquaintances()
		let (first, second) = (MailboxKey(number: 201), MailboxKey(number: 203))
		let bobs = MailboxKey(number: 202)

		// Bob has answered in the session, so he has joined it with the grant in its introduction.
		#expect(try carried(by: &alice) == nil)
		#expect(try carried(by: &bob) == bobs)
		try alice.deliver(to: &bob)
		#expect(try carried(by: &bob) == nil)

		alice.chat.grants.replaceStandingGrant(with: second, now: midnight)
		#expect(try carried(by: &alice) == second)
		#expect(try carried(by: &alice) == second)
		#expect(alice.chat.grants.standingGrantsToUnregister(now: midnight) == [])
		try alice.deliver(to: &bob)
		try bob.say("Noted")
		try bob.deliver(to: &alice)
		#expect(try carried(by: &alice) == nil)
		#expect(alice.chat.grants.standingGrantsToUnregister(now: midnight) == [first])
		while true {
			try bob.say("Used up")
			let delivery = try #require(bob.chat.deliveries.last)
			if delivery.grant == nil {
				#expect(delivery.key == second)
				break
			}
		}

		// Nothing tells that Bob joined a session that Alice founded, only that he founded one.
		(alice, bob) = try makeStrangers()
		try alice.start(with: bob)
		try bob.start(with: alice)
		try bob.deliver(to: &alice)
		try alice.accept(from: bob)
		#expect(try carried(by: &alice) == first)
		#expect(try carried(by: &alice) == first)
	}

	@Test("A mailbox key belongs to the conversation until no delivery to it can be left")
	func recognizesItsMailboxes() throws {
		var (alice, bob) = try makeStrangers()
		#expect(alice.chat.grants.ownMailboxKeys == [MailboxKey(number: 201)])
		try alice.start(with: bob)
		#expect(alice.chat.grants.ownMailboxKeys.count == 9)
		try alice.deliver(to: &bob)
		try bob.accept(from: alice)
		try bob.say("Hi")
		let delivery = try #require(bob.chat.deliveries.first)
		let body = try #require(delivery.body)
		let key = try #require(delivery.key)
		#expect(alice.chat.grants.ownMailboxKeys.contains(key))

		let before = alice
		alice.chat.receive(
			body, at: MailboxKey(number: 250), by: alice.scheme(), now: midnight)
		#expect(try alice.chat.snapshot == before.chat.snapshot)
		try alice.receive(delivery)
		#expect(alice.chat.texts == ["Hi"])
		#expect(alice.chat.grants.ownMailboxKeys.contains(key))

		let expiry = Date(
			timeIntervalSince1970: TimeInterval(try #require(delivery.grant).expiry))
		alice.chat.discardExpired(now: expiry + 90 * day - 1)
		#expect(alice.chat.grants.ownMailboxKeys.contains(key))
		alice.chat.discardExpired(now: expiry + 90 * day)
		#expect(alice.chat.grants.ownMailboxKeys == [MailboxKey(number: 201)])
	}

	@Test(
		"A Welcome goes through the peer's standing grant if one is held, and otherwise its DID mailbox"
	)
	func routesWelcomes() throws {
		var (alice, bob) = try makeStrangers()
		func welcome(from side: Side) throws -> (relay: String, key: MailboxKey?) {
			guard case .welcome(let welcome, let key) = side.chat.deliveries.last else {
				throw InMemoryScheme.Failure()
			}
			return (welcome.relay, key)
		}
		try alice.start(with: bob)
		#expect(try welcome(from: alice) == ("bob.example.com", nil))
		try alice.deliver(to: &bob)
		try bob.accept(from: alice)

		try bob.start(with: alice)
		#expect(
			try welcome(from: bob) == (
				"alice.example.com", alice.chat.grants.standingGrant
			))
		try bob.deliver(to: &alice)
		#expect(alice.chat.welcomes.count == 1)
		#expect(alice.chat.stalledSince == nil)

		// It tells nothing of the grants that Bob has left.
		try alice.accept(from: bob)
		try alice.say("Hi")
		#expect(try alice.chat.deliveries.last?.frame?.grants == [:])
	}

	@Test(
		"A Welcome waits if it came through a standing grant or a predecessor's grant or the policy admits it, and is disposed of at an ordinary grant"
	)
	func admitsWelcomes() throws {
		let (founder, stranger) = try makeStrangers()
		/// Has Bob receive a new Welcome of Alice's by each of `ways`. Returns whether it waits, and
		/// whether he can accept it though his policy doesn't admit her.
		func receive(_ ways: (inout Side, Data) -> Void...) throws -> (Bool, Bool) {
			var (alice, bob) = (founder, stranger)
			try alice.start(with: bob)
			guard case .welcome(let welcome, _) = alice.chat.deliveries.last else {
				throw InMemoryScheme.Failure()
			}
			let body = try #require(welcome.deliverableBody(at: midnight))
			for way in ways {
				way(&bob, body)
				try bob.store()
			}
			guard let welcome = bob.chat.welcomes.first else { return (false, false) }
			let isIn = bob.chat.accept(
				welcome, isAdmitted: false, with: alice.records(),
				as: [bob.member.identity.descriptor],
				by: bob.scheme(reading: alice),
				now: midnight)
			return (true, isIn)
		}
		func through(_ route: WelcomeRoute) -> (inout Side, Data) -> Void {
			{
				$0.chat.receive(
					welcome: $1, through: route, by: $0.scheme(), now: midnight)
			}
		}
		func at(_ key: UInt8) -> (inout Side, Data) -> Void {
			{
				$0.chat.receive(
					$1, at: MailboxKey(number: key), by: $0.scheme(),
					now: midnight)
			}
		}
		/// Has Bob give Alice the grants of the keys from 101.
		let giveGrants: (inout Side, Data) -> Void = { bob, _ in
			_ = bob.chat.grants.topUp(from: &bob.pool, now: midnight)
		}

		#expect(try receive(through(.didMailbox(isAdmitted: true))) == (true, false))
		#expect(try receive(through(.predecessorGrant)) == (true, true))
		#expect(try receive(at(202)) == (true, true))
		let replaceGrant: (inout Side, Data) -> Void = { bob, _ in
			bob.chat.grants.replaceStandingGrant(
				with: MailboxKey(number: 203), now: midnight)
		}
		#expect(try receive(replaceGrant, at(202)) == (true, true))

		// It is disposed of for good.
		let admitting = through(.predecessorGrant)
		#expect(
			try receive(through(.didMailbox(isAdmitted: false)), admitting) == (
				false, false
			))
		#expect(try receive(giveGrants, at(101), admitting) == (false, false))
	}

	@Test("A Welcome that was declined, accepted or refused never waits again")
	func declinesWelcomes() throws {
		var (alice, bob) = try makeStrangers()
		/// Returns the Welcome to a new session of Alice's, which Bob has received.
		func receiveWelcome() throws -> Delivery {
			try alice.start(with: bob)
			let welcome = try #require(alice.chat.deliveries.last)
			try bob.receive(welcome)
			#expect(bob.chat.welcomes.count == 1)
			return welcome
		}
		func expectForgotten(_ welcome: Delivery) throws {
			#expect(bob.chat.welcomes.isEmpty)
			try bob.receive(welcome)
			#expect(bob.chat.welcomes.isEmpty)
		}

		let declined = try receiveWelcome()
		try bob.receive(declined)
		#expect(bob.chat.welcomes.count == 1)
		let pending = try #require(bob.chat.welcomes.first)
		bob.chat.decline(pending)
		try expectForgotten(declined)
		#expect(bob.chat.needsSession)

		let refused = try receiveWelcome()
		/// Has Bob accept `welcome`. Returns whether he is in its session.
		func accept(_ welcome: PendingWelcome, isAdmitted: Bool) -> Bool {
			bob.chat.accept(
				welcome, isAdmitted: isAdmitted, with: alice.records(),
				as: [bob.member.identity.descriptor],
				by: bob.scheme(reading: alice), now: midnight)
		}
		// One that is gone stands for no other.
		bob.chat.decline(pending)
		var isAccepted = accept(pending, isAdmitted: true)
		#expect(!isAccepted)
		#expect(bob.chat.welcomes.count == 1)
		isAccepted = accept(try #require(bob.chat.welcomes.first), isAdmitted: false)
		#expect(!isAccepted)
		try expectForgotten(refused)
		#expect(bob.chat.needsSession)

		let accepted = try receiveWelcome()
		try bob.accept(from: alice)
		try expectForgotten(accepted)
		#expect(bob.chat.sessions.count == 1)
	}

	@Test("A leaf that a commit moves is checked, and later commits are checked against it")
	func takesUpNewLeaf() throws {
		var (alice, bob) = try makeAcquaintances()
		let credential = alice.member.keyPackage.credential
		let keys = ["leaf key", "second key", "third key"].map { Data($0.utf8) }
		/// Has Alice say `text` with a commit that moves her leaf to `key`.
		func say(_ text: String, movingTo key: Data) throws {
			alice.chat.sessions[0].session.group.prepareCommit(
				movingTo: key, with: credential)
			try alice.say(text)
			try alice.deliver(to: &bob)
		}

		try say("one", movingTo: keys[1])
		#expect(bob.chat.texts == ["Hi", "one"])
		for session in [alice.chat, bob.chat].map(\.sessions[0].session) {
			#expect(
				[session.group.ownLeaf, session.group.peerLeaf].map(\.key).contains(
					keys[1]))
		}
		#expect(
			alice.chat.sessions[0].session.ownSeat
				== bob.chat.sessions[0].session.peerSeat)
		try say("two", movingTo: keys[2])
		#expect(
			alice.chat.sessions[0].session.ownSeat
				== bob.chat.sessions[0].session.peerSeat)

		// No leaf may return to a key it held, and only the seats remember those.
		for key in keys[0...1] {
			let before = alice
			#expect(throws: ConversationError.invalidLeaf) {
				try say("three", movingTo: key)
			}
			#expect(alice.chat.sent.lastSeq == before.chat.sent.lastSeq)
			#expect(alice.chat.texts == before.chat.texts)
			#expect(alice.chat.deliveries.isEmpty)
			alice = before
		}
		let returned = try alice.chat.sessions[0].session.group.protect(
			StrictCBOR.encode(
				CohortEnvelope(
					seq: 9, content: StrictCBOR.encode(Content.text("three")))),
			movingTo: keys[1], with: credential)
		try bob.receive(
			.message(returned, to: .standingGrant(bob.chat.grants.standingGrant)))
		#expect(bob.chat.texts == ["Hi", "one", "two"])
		#expect(bob.chat.sessions[0].session.group.peerLeaf.key == keys[2])
		#expect(bob.chat.stalledSince == nil)
	}
}
