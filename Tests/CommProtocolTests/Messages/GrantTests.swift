import Foundation
import Testing

@testable import CommProtocol

struct GrantTests {
	@Test("A grant encodes as an integer-keyed map, and decodes back")
	func grantRoundTrips() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A grant with an unknown key decodes, and one missing a field or with a short key does not"
	)
	func grantDecodingIsOpenButComplete() throws {
		Issue.record("unimplemented")
	}

	@Test("A grant expires at the first 00:00 UTC at least 30 days after minting")
	func expiryIsMidnightAtLeastThirtyDaysOn() throws {
		Issue.record("unimplemented")
	}

	@Test("A delivery may not start within a day of expiry")
	func unusableInItsLastDay() throws {
		Issue.record("unimplemented")
	}

	@Test("A grant counts toward supply while more than half its lifetime remains")
	func countsForHalfItsLifetime() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Grants and supplies stored as JSON read back"
	)
	func grantsSurviveJSON() throws {
		Issue.record("unimplemented")
	}
}
