import Testing

@testable import CommProtocol

struct IntroductionTests {
	@Test(
		"Known encodings decode to the fields they were made from, and encode to the same bytes"
	)
	func codesKnownIntroductions() throws {
		Issue.record("unimplemented")
	}

	@Test("Unknown keys are ignored")
	func ignoresUnknownKeys() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"An introduction without grants or a standing grant, or with an empty map of grants, does not parse"
	)
	func rejectsBrokenIntroductions() throws {
		Issue.record("unimplemented")
	}

	@Test("A supply that cannot be read leaves the rest of the introduction readable")
	func keepsReadableSupplies() throws {
		Issue.record("unimplemented")
	}

	@Test("An introduction is not created without grants for each member it names")
	func needsGrants() throws {
		Issue.record("unimplemented")
	}
}
