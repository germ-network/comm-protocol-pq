import Testing
import VectorSupport

@testable import CommProtocol

struct CohortTests {
	/// DIDs in no particular order, and the order another implementation put them in.
	struct Vector: Decodable {
		let name: String
		let dids: [String]
		let members: [String]
	}

	@Test("Members are indexed by the bytes of their DIDs, as in another implementation")
	func indexesMembersBytewise() throws {
		Issue.record("unimplemented")
	}

	@Test("A DID outside the cohort has no index")
	func givesNoIndexToOthers() {
		Issue.record("unimplemented")
	}
}
