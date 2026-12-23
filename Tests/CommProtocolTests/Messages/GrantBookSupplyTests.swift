import Foundation
import Testing

@testable import CommProtocol

struct GrantBookSupplyTests {
	@Test("A founder's introduction gives every other member a full supply, sharing no grant")
	func introductionSuppliesEveryMember() throws {
		Issue.record("unimplemented")
	}

	@Test("A member is topped up to the target once its supply is below half")
	func topsUpBelowHalf() throws {
		Issue.record("unimplemented")
	}

	@Test("A grant past half its lifetime stops counting, so an idle member is topped up")
	func agedGrantsStopCounting() throws {
		Issue.record("unimplemented")
	}

	@Test("A delivery through the standing grant means the sender's supply is exhausted")
	func standingGrantDeliveryMeansExhausted() throws {
		Issue.record("unimplemented")
	}

	@Test("A pool that runs out tops up as far as it goes, and the rest later")
	func shortPoolTopsUpPartially() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"After a relay change a top-up is the whole target, since the holder discards the old grants"
	)
	func topUpAfterRelayChangeIsWhole() throws {
		Issue.record("unimplemented")
	}

	@Test("A member that starts a new lineage is given a full supply again")
	func newLineageIsSuppliedAgain() throws {
		Issue.record("unimplemented")
	}

	@Test("An index outside the cohort, or this member's own, changes nothing")
	func foreignIndexesChangeNothing() throws {
		Issue.record("unimplemented")
	}

	@Test("A stored book reads back and goes on as before")
	func bookSurvivesStorage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A delivery to a replaced standing grant also means the sender's supply is exhausted"
	)
	func replacedStandingGrantDeliveryMeansExhausted() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A relay change alone tops up nobody whose supply is at least half"
	)
	func relayChangeAloneTopsUpNobody() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A top-up that an empty pool cannot serve leaves the grants for the old relay counted"
	)
	func emptyPoolAfterRelayChangeDropsNothing() throws {
		Issue.record("unimplemented")
	}
}
