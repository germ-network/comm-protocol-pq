import Testing

@testable import CommProtocol

@Suite("Changes of identity key")
struct ConversationKeyChangeTests {
	@Test(
		"After a proven succession the session, the stream and delivery go on, with no notice"
	)
	func continuesAcrossSuccession() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"After a discontinuous change nothing is sent in the old sessions, and the notice counts what was lost in every change since it was shown"
	)
	func replacesSessions() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A message from an old session after a discontinuous change enters no view and moves no active session, and the application may show it"
	)
	func setsOldSessionAside() throws {
		Issue.record("unimplemented")
	}

	@Test("Acknowledgements and grants in a message from an old session change nothing")
	func ignoresRestOfOldFrames() throws {
		Issue.record("unimplemented")
	}

	@Test("An old session stays over when its seat takes up the new key of the same lineage")
	func keepsOldSeatOut() throws {
		Issue.record("unimplemented")
	}

	@Test("What was still to be delivered to the old key is not")
	func dropsOldDeliveries() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The new session brings the peer grants and the standing grant again, and takes the peer's new ones"
	)
	func startsOverWithNewKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome that is the first news of a discontinuous change is accepted with the change"
	)
	func acceptsWelcomeWithNewKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"An unendorsed or stale key is accepted only if the application consented to that very reading, and then as a discontinuous change"
	)
	func acceptsUnproven() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A session whose seat takes up a key that is no predecessor of the current one is over, and its messages are doubtful"
	)
	func endsForkedSession() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"After this member starts a new lineage its later writes win, no old session is active, and old sessions still receive"
	)
	func startsOwnLineage() throws {
		Issue.record("unimplemented")
	}
}
