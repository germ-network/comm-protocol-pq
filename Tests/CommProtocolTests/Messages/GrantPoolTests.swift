import Foundation
import Testing

@testable import CommProtocol

struct GrantPoolTests {
	@Test(
		"The pool reports how many grants to mint, not counting those past half their lifetime"
	)
	func shortfallCountsFreshGrants() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Grants are drawn soonest-expiring first, each once, and never past half their lifetime"
	)
	func drawsFreshGrantsOnce() throws {
		Issue.record("unimplemented")
	}

	@Test("Each standing grant is taken once")
	func takesEachStandingGrantOnce() throws {
		Issue.record("unimplemented")
	}

	@Test("After a relay change only grants minted at the new relay are handed out")
	func relayChangeStopsHandingOutOldGrants() throws {
		Issue.record("unimplemented")
	}

	@Test("A former relay has to accept until the last grant minted there expires")
	func formerRelayAcceptsUntilLastExpiry() throws {
		Issue.record("unimplemented")
	}

	@Test("A batch that arrives after its relay was replaced extends that relay's duty only")
	func lateBatchFromFormerRelay() throws {
		Issue.record("unimplemented")
	}
}
