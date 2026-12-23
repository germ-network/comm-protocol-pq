import Testing

@testable import CommProtocol

struct OneToOneSessionTests {
	@Test(
		"A founded session seats both members, and keeps the depth of the peer at formation when its seat moves"
	)
	func seatsBothMembers() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The Welcome opens for the recipient, with the introduction and the founder's KeyPackage"
	)
	func welcomeCarriesIntroduction() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome is delivered up to one day after the peer's KeyPackage was read, and not later"
	)
	func withholdsStaleWelcome() throws {
		Issue.record("unimplemented")
	}

	@Test("No session is founded between two KeyPackages of one DID")
	func refusesOwnDID() throws {
		Issue.record("unimplemented")
	}

	@Test("A session and its Welcome are the same after they are stored")
	func survivesStorage() throws {
		Issue.record("unimplemented")
	}
}
