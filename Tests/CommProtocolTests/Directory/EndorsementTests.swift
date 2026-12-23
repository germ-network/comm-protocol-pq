import Foundation
import Testing

@testable import CommProtocol

struct EndorsementTests {
	@Test(
		"A succession is endorsed by its proof hash in the record that its predecessor's authority keeps for the DID"
	)
	func acceptsEndorsement() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A record in another repository, at another path, for another DID or without the proof hash endorses nothing"
	)
	func ignoresOtherRecords() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A change of authority is endorsed by the old authority, not by the new one"
	)
	func asksTheOldAuthority() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"One record endorses every succession from its authority, and none from another"
	)
	func countsPerAuthority() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"One record that lists the proof hash is enough, whatever the authority's other records say"
	)
	func acceptsAnyEndorsingRecord() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A held change is released by an endorsement that comes later"
	)
	func releasesHeldChange() throws {
		Issue.record("unimplemented")
	}
}
