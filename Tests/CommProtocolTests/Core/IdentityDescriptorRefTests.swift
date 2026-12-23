import Foundation
import Testing

@testable import CommProtocol

struct IdentityDescriptorRefTests {
	@Test("Only 34 bytes that start with a supported suite are a reference")
	func acceptsOnlyItsOwnForm() throws {
		Issue.record("unimplemented")
	}

	@Test("A reference resolves only to the well-formed descriptor it names")
	func resolvesOnlyWhatItNames() throws {
		Issue.record("unimplemented")
	}
}
