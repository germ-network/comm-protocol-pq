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
		for vector in try VectorFile.load("member-index", as: [Vector].self) {
			let cohort = Cohort(Set(try vector.dids.map { try #require(DID($0)) }))
			let members = try vector.members.map { try #require(DID($0)) }
			#expect(cohort.members == members, "\(vector.name)")
			#expect(
				members.map(cohort.index(of:)) == members.indices.map(UInt64.init),
				"\(vector.name)")
		}
	}

	@Test("A DID outside the cohort has no index")
	func givesNoIndexToOthers() {
		#expect(Cohort([aliceDID]).index(of: bobDID) == nil)
	}
}
