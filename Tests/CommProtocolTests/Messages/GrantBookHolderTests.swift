import Foundation
import Testing

@testable import CommProtocol

struct GrantBookHolderTests {
	@Test("A holder uses the soonest-expiring grant first, once each, then the standing grant")
	func holderUsesSoonestExpiringFirst() throws {
		Issue.record("unimplemented")
	}

	@Test("A holder passes over a grant in its last day")
	func holderSkipsGrantsInTheirLastDay() throws {
		Issue.record("unimplemented")
	}

	@Test("Grants for a new host displace those held for another, for that member alone")
	func newHostDisplacesOldGrants() throws {
		Issue.record("unimplemented")
	}

	@Test("A grant received twice is held once")
	func repeatedGrantIsHeldOnce() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A holder keeps the standing grant from the latest frame, whatever order they arrive in"
	)
	func holderKeepsLatestStandingGrant() throws {
		Issue.record("unimplemented")
	}

	@Test("An introduction does not displace a standing grant that came in a frame")
	func introductionDoesNotDisplaceReplacement() throws {
		Issue.record("unimplemented")
	}

	@Test("A member's new stream can replace its standing grant from frame 1")
	func newStreamReplacesStandingGrant() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new lineage's Introduction replaces the standing grant held from the old one"
	)
	func newLineageIntroductionReplacesStandingGrant() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Only this member's own entry of the grants received is held"
	)
	func holdsOnlyItsOwnEntry() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A supply naming two hosts keeps both and displaces any other"
	)
	func supplyNamingTwoHosts() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Nothing is held from, or addressed to, an index outside the cohort or this member's own"
	)
	func foreignIndexesHoldNothing() throws {
		Issue.record("unimplemented")
	}
}
