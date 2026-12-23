import Foundation
import Testing

@testable import CommProtocol

struct SeatBindingTests {
	@Test("A seat with the pinned descriptor is current")
	func pinnedDescriptorIsCurrent() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A seat with a predecessor is pending if the change from it was continuous, and broken if not"
	)
	func continuousPredecessorIsPending() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A seat with a later descriptor of the lineage is ahead until the pin reaches it"
	)
	func laterDescriptorIsAhead() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A seat with another descriptor at the pinned depth, or of another lineage, is broken"
	)
	func otherDescriptorIsBroken() throws {
		Issue.record("unimplemented")
	}
}
