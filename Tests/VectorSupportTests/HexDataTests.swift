import Foundation
import Testing
import VectorSupport

struct HexDataTests {
	@Test("Either case decodes, and encoding writes lowercase")
	func decodesEitherCaseAndEncodesLowercase() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A string that is not whole hex bytes is rejected",
		arguments: ["0", "abc", "zz", "+f", "-0", "0x", " 1", "é"])
	func rejectsNonHex(_ string: String) throws {
		Issue.record("unimplemented")
	}
}
