import Foundation
import Testing

@testable import VectorSupport

struct VectorFileTests {
	@Test("An area's records decode from its JSON file, hex fields as bytes")
	func loadsAreaFile() throws {
		Issue.record("unimplemented")
	}

	@Test("Vectors are read from test-vectors at the package root")
	func directoryIsAtPackageRoot() {
		Issue.record("unimplemented")
	}

	@Test("A missing area throws")
	func missingAreaThrows() {
		Issue.record("unimplemented")
	}
}
