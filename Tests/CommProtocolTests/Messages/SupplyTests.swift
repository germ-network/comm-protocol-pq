import Foundation
import Testing

@testable import CommProtocol

struct SupplyTests {
	@Test("Grants sharing a host and an expiry are grouped so that neither repeats")
	func groupsByHostThenExpiry() throws {
		Issue.record("unimplemented")
	}

	@Test("A supply decodes to the grants that were encoded")
	func supplyRoundTrips() throws {
		Issue.record("unimplemented")
	}

	@Test("A group that cannot be decoded is skipped and the rest kept")
	func skipsUndecodableGroups() throws {
		Issue.record("unimplemented")
	}

	@Test("A supply with no groups neither encodes nor decodes")
	func rejectsEmptySupply() throws {
		Issue.record("unimplemented")
	}
}
