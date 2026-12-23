import Testing

@testable import CommProtocol

@Suite("Waiting for what is missing")
struct ConversationHoldTests {
	@Test(
		"A commit to an identity key not yet read waits with the messages after it, and all arrive once the key record is read"
	)
	func holdsUnresolvedCommit() throws {
		Issue.record("unimplemented")
	}

	@Test("A message that comes before the commit it depends on arrives when the commit does")
	func takesMessagesOutOfOrder() throws {
		Issue.record("unimplemented")
	}

	@Test("While a peer's commit waits, this member goes on sending in the session as it was")
	func sendsWhileCommitWaits() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Messages from a key that waits for an endorsement arrive once it is endorsed, and none before"
	)
	func holdsDuringEndorsement() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A commit to a key that was succeeded already is taken with the hops of the current key record"
	)
	func resolvesOlderKeys() throws {
		Issue.record("unimplemented")
	}

	@Test("Messages that come before their session is accepted arrive when it is")
	func holdsMessagesBeforeWelcome() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"An invalid commit is discarded with its message, this member still sends, and what the peer sends next waits"
	)
	func discardsInvalidCommit() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"What is held is discarded an absence horizon after it came, and a Welcome never waits again"
	)
	func discardsAtHorizon() throws {
		Issue.record("unimplemented")
	}

	@Test("Messages are stalled since the oldest that no later session replaces")
	func asksForWayOut() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome waits while no record holds its KeyPackage, and keeps one that was seen")
	func holdsWelcomeWithoutRecord() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome waits while the peer's key is unusable, unendorsed or stale")
	func holdsWelcomeWithoutKey() throws {
		Issue.record("unimplemented")
	}
}
