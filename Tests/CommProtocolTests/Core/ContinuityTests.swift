import Foundation
import Testing

@testable import CommProtocol

struct ContinuityTests {
	@Test(
		"Valid, endorsed hops from the known key to the current one make the change continuous"
	)
	func followsValidEndorsedHops() throws {
		Issue.record("unimplemented")
	}

	@Test("Hops before the known key affect nothing, valid or not")
	func ignoresHopsBeforeThePin() throws {
		Issue.record("unimplemented")
	}

	@Test("Only a hop from a descriptor that names an authority needs an endorsement")
	func asksOnlyForNamedAuthorities() throws {
		Issue.record("unimplemented")
	}

	@Test("Hops without their endorsement are reported, oldest first")
	func reportsUnendorsedHops() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A hop missing at the start, in the middle or at the end makes the change discontinuous"
	)
	func missingHopIsDiscontinuous() throws {
		Issue.record("unimplemented")
	}

	@Test("An invalid hop makes the change discontinuous, endorsed or not")
	func invalidHopIsDiscontinuous() throws {
		Issue.record("unimplemented")
	}

	@Test("A change to another lineage, or to another branch of a fork, is discontinuous")
	func otherLineagesAndForksAreDiscontinuous() throws {
		Issue.record("unimplemented")
	}

	@Test("Staying at a key, or going back to an earlier one, is not a continuous change")
	func changeIsForwardOnly() throws {
		Issue.record("unimplemented")
	}
}
