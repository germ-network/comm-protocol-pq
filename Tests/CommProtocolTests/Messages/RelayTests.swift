import Foundation
import Testing

@testable import CommProtocol

struct RelayTests {
	@Test("A DID mailbox refuses anything but a Welcome")
	func didMailboxRefusesNonWelcome() async throws {
		Issue.record("unimplemented")
	}

	@Test("A DID mailbox refuses a sender the recipient does not admit")
	func didMailboxRefusesUnadmittedSender() async throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Two members reach each other through grants, then standing grants, across a relay change"
	)
	func membersStayReachableAcrossRelayChange() async throws {
		Issue.record("unimplemented")
	}

	@Test(
		"An entry is kept past its grant's expiry until acknowledged or the absence horizon passes"
	)
	func entriesOutliveGrantExpiry() async throws {
		Issue.record("unimplemented")
	}
}
