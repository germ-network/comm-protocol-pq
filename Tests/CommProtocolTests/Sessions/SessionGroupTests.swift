import Testing

@testable import CommProtocol

/// What callers rely on from any session scheme, shown for the test double.
struct SessionGroupTests {
	@Test("A frame reaches the other member once, and opens in no other group")
	func carriesFramesOnce() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A commit whose leaf is refused leaves no trace if the copy it was applied to is dropped"
	)
	func discardedCopyLeavesNoTrace() throws {
		Issue.record("unimplemented")
	}
}
