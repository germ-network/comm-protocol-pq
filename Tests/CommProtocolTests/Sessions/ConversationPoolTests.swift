import Testing

@testable import CommProtocol

@Suite("Several sessions")
struct ConversationPoolTests {
	@Test("Two members that found sessions at once receive in both and come to send in one")
	func convergesAfterGlare() throws {
		Issue.record("unimplemented")
	}

	@Test("A late message arrives in an older session and doesn't make it active")
	func movesOnlyForward() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"After a forged, very high number every later message still arrives, and a new session becomes active"
	)
	func survivesForgedNumber() throws {
		Issue.record("unimplemented")
	}

	@Test("Founding or accepting a session makes it active, whatever numbers were seen")
	func activatesFormedSession() throws {
		Issue.record("unimplemented")
	}

	@Test("A session can be founded while the peer still has all its grants")
	func foundsWithFullSupply() throws {
		Issue.record("unimplemented")
	}

	@Test("A session this member founded is unanswered until the peer writes in it")
	func staysUnansweredUntilPeerWrites() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Once it is too late to deliver a Welcome, its session is no longer active and still receives"
	)
	func leavesUndeliveredSession() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A session is dropped an absence horizon after its last use, and never while active or in use"
	)
	func dropsIdleSessions() throws {
		Issue.record("unimplemented")
	}
}
