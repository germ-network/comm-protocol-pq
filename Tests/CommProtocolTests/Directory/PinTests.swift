import Foundation
import Testing

@testable import CommProtocol

struct PinTests {
	@Test("A stored pin decodes to the same pin, in JSON and in CBOR")
	func survivesStorage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A classical pin holds a classical key and nothing else, and never replaces one that has seen a post-quantum key"
	)
	func pinsClassicalKeys() throws {
		Issue.record("unimplemented")
	}
}
