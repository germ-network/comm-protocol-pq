import Testing

@testable import CommProtocol

@Suite("Talking in one session")
struct ConversationTests {
	@Test("A founder and the peer that accepts exchange messages in the session")
	func foundsAndAnswers() throws {
		Issue.record("unimplemented")
	}

	@Test("A conversation goes on the same if it is stored and restored after every call")
	func resumesFromStorage() throws {
		Issue.record("unimplemented")
	}

	@Test("A conversation is with another DID, and takes no pin but that DID's")
	func createsForTwo() throws {
		Issue.record("unimplemented")
	}

	@Test("A call that throws changes neither the conversation nor the pool")
	func throwsWithoutChange() throws {
		Issue.record("unimplemented")
	}

	@Test("The founder can send at first contact only once the peer has written")
	func waitsForFirstAnswer() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A message is delivered once an answer acknowledges it, and not delivered if one marks it missing"
	)
	func reportsDelivery() throws {
		Issue.record("unimplemented")
	}

	@Test("A body that a relay hands out twice is taken once and stalls nothing")
	func takesRepeatedBodyOnce() throws {
		Issue.record("unimplemented")
	}

	@Test("A frame or a content that doesn't parse shows nothing, and later messages arrive")
	func ignoresUnreadableFrame() throws {
		Issue.record("unimplemented")
	}

	@Test("A message is in the thread of its latest write")
	func labelsThreads() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Messages go to the peer's grants, soonest-expiring first, and the peer's supply is topped up as it is spent"
	)
	func spendsAndTopsUpGrants() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"With no grant left, a message goes through the standing grant, and the answer brings new grants"
	)
	func fallsBackToStandingGrant() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A standing grant is sent until the peer has joined with it or acknowledged it, and a replaced one is used no more"
	)
	func repeatsStandingGrant() throws {
		Issue.record("unimplemented")
	}

	@Test("A mailbox key belongs to the conversation until no delivery to it can be left")
	func recognizesItsMailboxes() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome goes through the peer's standing grant if one is held, and otherwise its DID mailbox"
	)
	func routesWelcomes() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome waits if it came through a standing grant or a predecessor's grant or the policy admits it, and is disposed of at an ordinary grant"
	)
	func admitsWelcomes() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome that was declined, accepted or refused never waits again")
	func declinesWelcomes() throws {
		Issue.record("unimplemented")
	}

	@Test("A leaf that a commit moves is checked, and later commits are checked against it")
	func takesUpNewLeaf() throws {
		Issue.record("unimplemented")
	}
}
