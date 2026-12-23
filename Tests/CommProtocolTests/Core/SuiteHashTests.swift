import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct SuiteHashTests {
	struct Vector: Decodable {
		let name: String
		let suite: UInt16
		let label: String
		let inputs: [HexData]
		let digest: HexData
	}

	@Test("Every label's hash matches an independently computed digest")
	func matchesKnownAnswers() throws {
		Issue.record("unimplemented")
	}

	@Test("Each kind of value enters in its own byte form, and a list as its labelled hash")
	func inputsTakeTheirByteForms() throws {
		Issue.record("unimplemented")
	}
}
