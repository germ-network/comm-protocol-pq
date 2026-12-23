import Foundation
import Testing

@testable import CommProtocol

@Suite("Taking up a new identity key")
struct ConversationRotationTests {
	@Test(
		"After this member's succession its next message presents the new key, the ones after make no further commit, and the conversation goes on both ways"
	)
	func takesUpKey() throws {
		var (alice, bob) = try makeAcquaintances()
		let session = alice.chat.activeSessionID
		// The ciphersuite sets the scheme of the leaf key, whatever that of the identity key is.
		alice.chat.sessions[0].session.group.keyScheme = 0x0904
		bob.chat.sessions[0].session.group.keyScheme = 0x0904
		try alice.succeed(seed: 3)
		let successor = alice.member.identity
		#expect(!alice.needsSession)
		let reference = try alice.say("one", as: successor)
		#expect(alice.presented == successor.descriptor)
		let leaf = alice.chat.sessions[0].session.group.ownLeaf
		try alice.say("two", as: successor)
		#expect(alice.chat.sessions[0].session.group.ownLeaf == leaf)

		// Bob can't tell whose the leaf is before he reads the key record.
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi"])
		try bob.refresh(from: alice)
		#expect(bob.chat.texts == ["Hi", "one", "two"])
		#expect(bob.chat.sessions[0].session.peerSeat.descriptor == successor.descriptor)
		try bob.say("three")
		try bob.deliver(to: &alice)
		try alice.say("four", as: successor)
		try alice.deliver(to: &bob)
		for side in [alice, bob] {
			#expect(side.chat.texts == ["Hi", "four", "one", "three", "two"])
			#expect(side.chat.activeSessionID == session)
			#expect(side.chat.keyChangeNotice == nil)
		}
		#expect(alice.chat.deliveryState(of: reference) == .delivered)
	}

	@Test(
		"A new key waits until this member may commit, and messages go on without it"
	)
	func waitsForTurn() throws {
		var (alice, bob) = try makeAcquaintances()
		let first = alice.member.identity.descriptor
		try alice.succeed(seed: 3)
		let successor = alice.member.identity
		alice.chat.sessions[0].session.group.isOwnTurn = false
		try alice.say("one", as: successor)
		#expect(alice.presented == first)

		// A commit made before keeps the credential, and is no reason to stop.
		let leaf = alice.chat.sessions[0].session.group.ownLeaf
		alice.chat.sessions[0].session.group.prepareCommit(
			movingTo: Data("next leaf key".utf8), with: leaf.credential)
		try alice.say("two", as: successor)
		#expect(alice.chat.sessions[0].session.group.ownLeaf != leaf)
		#expect(alice.presented == first)
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "one", "two"])

		alice.chat.sessions[0].session.group.isOwnTurn = true
		try alice.say("three", as: successor)
		#expect(alice.presented == successor.descriptor)
		try bob.refresh(from: alice)
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "one", "three", "two"])
	}

	@Test(
		"An identity key can't be used before this member has read it in its own key record, and messages go on without it"
	)
	func needsPublishedKey() throws {
		func pin(
			from side: Side, comparedWith pin: Pin? = nil,
			endorsedBy endorsements: [VerifiedRecord<AuthorityRecord>] = []
		) throws -> Pin {
			let reading = KeyRecordReading(
				of: aliceDID, from: [side.keyRecord], comparedWith: pin,
				endorsedBy: endorsements)
			switch try #require(reading) {
			case .accepted(let pin), .unendorsed(_, holding: let pin, _): return pin
			case .discontinuous, .stale: throw InMemoryScheme.Failure()
			}
		}

		var (alice, bob) = try makeAcquaintances(authority: carolDID)
		let first = alice.member.identity
		let before = try pin(from: alice)
		#expect(
			OwnIdentity(signingKey: first.key, pin: before)?.descriptor
				== first.descriptor)
		try alice.succeed(seed: 3)
		let successor = alice.member.identity
		let unendorsed = try pin(from: alice, comparedWith: before)
		for (text, pin) in [("one", before), ("two", unendorsed)] {
			let identity = OwnIdentity(signingKey: successor.key, pin: pin)
			#expect(identity == nil)
			try alice.chat.send(
				.text(text), takingUp: identity, drawingOn: &alice.pool,
				now: midnight)
			#expect(alice.presented == first.descriptor)
		}
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "one", "two"])

		let endorsed = try pin(
			from: alice, comparedWith: before, endorsedBy: [endorsement(of: alice)])
		#expect(OwnIdentity(signingKey: first.key, pin: endorsed) == nil)
		let identity = try #require(OwnIdentity(signingKey: successor.key, pin: endorsed))
		try alice.chat.send(
			.text("three"), takingUp: identity, drawingOn: &alice.pool, now: midnight)
		#expect(alice.presented == successor.descriptor)

		// A classical key is in the declaration, not in a key record.
		let classical = try Identity(seed: Data(repeating: 6, count: 32), suite: .suite0)
		let declared = try #require(Pin(classical: classical.descriptor, replacing: nil))
		#expect(OwnIdentity(signingKey: classical.key, pin: declared) == nil)
	}

	@Test(
		"A leaf moves over several successions at once"
	)
	func skipsKeys() throws {
		var (alice, bob) = try makeAcquaintances()
		for (seeds, depth) in [([3, 4], 2), ([5, 6, 7], 5)] as [([UInt8], UInt64)] {
			for seed in seeds { try alice.succeed(seed: seed) }
			try alice.say("\(depth)", as: alice.member.identity)
			#expect(alice.presented == alice.member.identity.descriptor)
			#expect(alice.presented?.depth == depth)
			try bob.refresh(from: alice)
			try alice.deliver(to: &bob)
			#expect(bob.chat.texts.contains("\(depth)"))
			#expect(bob.chat.sessions[0].session.peerSeat.descriptor.depth == depth)
		}
		#expect(bob.chat.sessions.count == 1)
	}

	@Test(
		"Both members can take up new keys in one session"
	)
	func takesUpBothKeys() throws {
		var (alice, bob) = try makeAcquaintances()
		try alice.succeed(seed: 3)
		try bob.succeed(seed: 4)
		try alice.refresh(from: bob)
		try bob.refresh(from: alice)
		try alice.say("one", as: alice.member.identity)
		try bob.say("two", as: bob.member.identity)
		try alice.deliver(to: &bob)
		try bob.deliver(to: &alice)
		try alice.say("three", as: alice.member.identity)
		try alice.deliver(to: &bob)
		try bob.say("four", as: bob.member.identity)
		try bob.deliver(to: &alice)
		for (side, other) in [(alice, bob), (bob, alice)] {
			#expect(side.chat.texts == ["Hi", "four", "one", "three", "two"])
			#expect(side.presented == side.member.identity.descriptor)
			#expect(
				side.chat.sessions.map(\.session.peerSeat.descriptor)
					== [other.member.identity.descriptor])
		}
	}

	@Test(
		"A Welcome to a KeyPackage of this member's earlier key can be accepted, and the first message there presents the current one"
	)
	func takesUpKeyAfterAccepting() throws {
		var (alice, bob) = try makeStrangers()
		let first = bob.member.identity.descriptor
		try alice.start(with: bob)
		try bob.succeed(seed: 3)
		try alice.deliver(to: &bob)
		let isIn = try bob.accept(from: alice)
		#expect(isIn)
		#expect(bob.presented == first)
		#expect(!bob.needsSession)
		try bob.say("Hi", as: bob.member.identity)
		#expect(bob.presented == bob.member.identity.descriptor)

		try alice.refresh(from: bob)
		try bob.deliver(to: &alice)
		#expect(alice.chat.texts == ["Hi"])
		try alice.say("Hi, Bob")
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "Hi, Bob"])
	}

	@Test(
		"If a commit presents another key than the one to take up, nothing is sent and nothing changes"
	)
	func refusesCommitToOtherKey() throws {
		var (alice, _) = try makeAcquaintances()
		let first = alice.member.identity
		try alice.succeed(seed: 3)
		let successor = alice.member.identity
		let other = try first.successor(seed: 4)
		let later = try successor.successor(seed: 5)
		let context = CredentialContext.oneToOne(groupID: alice.chat.sessions[0].id)
		let key = Data("next leaf key".utf8)
		let commits: [(credential: Data, identity: Identity?)] = [
			(try other.leafCredential(in: context, for: key), successor),
			(try later.leafCredential(in: context, for: key), successor),
			(try successor.leafCredential(in: context, for: key), nil),
			// Of the right key, but for another leaf key.
			(try successor.leafCredential(in: context), successor),
		]
		for (credential, identity) in commits {
			var changed = alice
			changed.chat.sessions[0].session.group.prepareCommit(
				movingTo: key, with: credential)
			let before = changed
			#expect(throws: ConversationError.invalidLeaf) {
				try changed.say("one", as: identity)
			}
			#expect(try changed.chat.snapshot == before.chat.snapshot)
			#expect(
				changed.pool.shortfall(below: 60, now: midnight)
					== before.pool.shortfall(below: 60, now: midnight))
		}

		alice.chat.sessions[0].session.group.prepareCommit(
			movingTo: key, with: try successor.leafCredential(in: context, for: key))
		try alice.say("one", as: successor)
		#expect(alice.presented == successor.descriptor)
	}

	@Test(
		"With a key of another lineage a session is needed, and an earlier key of the lineage changes nothing"
	)
	func keepsToLineage() throws {
		var (alice, bob) = try makeAcquaintances()
		let first = alice.member.identity
		let stranger = try Identity(seed: Data(repeating: 9, count: 32))
		#expect(alice.chat.needsSession(as: stranger.descriptor))
		let before = alice
		#expect(throws: ConversationError.noSession) {
			try alice.say("one", as: stranger)
		}
		#expect(try alice.chat.snapshot == before.chat.snapshot)

		try alice.succeed(seed: 3)
		let successor = alice.member.identity
		try alice.say("one", as: successor)
		let leaf = alice.chat.sessions[0].session.group.ownLeaf
		for (text, identity) in [("two", first), ("three", try first.successor(seed: 4))] {
			#expect(!alice.chat.needsSession(as: identity.descriptor))
			try alice.say(text, as: identity)
			#expect(alice.chat.sessions[0].session.group.ownLeaf == leaf)
			#expect(alice.presented == successor.descriptor)
		}
		try bob.refresh(from: alice)
		try alice.deliver(to: &bob)
		#expect(bob.chat.texts == ["Hi", "one", "three", "two"])
	}

	@Test(
		"A session that the peer hasn't answered is founded again after a succession, and what was sent in the earlier one turns out not delivered"
	)
	func foundsUnansweredSessionAgain() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A session that the peer has answered is not founded again, and presents the key with its next message"
	)
	func keepsAnsweredSession() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"If the peer accepted before the succession, its late answer arrives, nothing is lost, and the next message takes the key up there"
	)
	func takesLateAnswer() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Founding again withdraws the Welcomes of the earlier key that are still to be delivered, and no others"
	)
	func withdrawsEarlierWelcomes() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new session presents the new key at once though the peer is silent"
	)
	func presentsKeyWithoutTurn() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"After only the KeyPackage is replaced, an unanswered session needs no founding again, and its Welcome can be accepted"
	)
	func keepsSessionOfReplacedKeyPackage() throws {
		Issue.record("unimplemented")
	}
}

extension Side {
	/// The descriptor that this member's leaf presents in the active session.
	fileprivate var presented: IdentityDescriptor? {
		chat.sessions.first { $0.id == chat.activeSessionID }?.session.ownSeat.descriptor
	}
}
