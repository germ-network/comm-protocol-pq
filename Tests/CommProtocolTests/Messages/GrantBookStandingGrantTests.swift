import Foundation
import Testing

@testable import CommProtocol

struct GrantBookStandingGrantTests {
	@Test(
		"A member that founded no session sends its first standing grant until every member acknowledges a frame that carried it"
	)
	func nonFounderSendsFirstStandingGrantToEveryMember() throws {
		Issue.record("unimplemented")
	}

	@Test("A founder stops sending its first standing grant once every member has joined")
	func founderStopsOnceEveryMemberJoined() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A replacement is sent until acknowledged, even if every member joined a session introduced with it"
	)
	func replacementIsSentUntilAcknowledged() throws {
		Issue.record("unimplemented")
	}

	@Test("An acknowledgement of a frame sent before the replacement does not count")
	func earlierAcknowledgementDoesNotCount() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A replaced standing grant stays registered until every member acknowledges the current one"
	)
	func replacedStaysRegisteredUntilAcknowledged() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A replaced standing grant is unregistered after the absence horizon, acknowledged or not"
	)
	func replacedIsUnregisteredAfterHorizon() throws {
		Issue.record("unimplemented")
	}

	@Test("A member that starts a new lineage is sent the standing grant again")
	func newLineageIsSentStandingGrantAgain() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A first standing grant is still sent when some members joined and the others acknowledged"
	)
	func joinsAndAcknowledgementsDoNotCombine() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A join introduced with another standing grant than the current one does not count"
	)
	func joinWithAnotherStandingGrantDoesNotCount() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A join or confirmation by an index outside the cohort, or this member's own, does not count"
	)
	func foreignIndexesDoNotCount() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A stored book keeps what it holds and where its standing grant stands"
	)
	func standingGrantStateSurvivesStorage() throws {
		Issue.record("unimplemented")
	}
}
