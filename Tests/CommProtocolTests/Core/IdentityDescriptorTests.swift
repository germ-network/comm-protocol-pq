import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct IdentityDescriptorTests {
	/// Encodings and references computed by another implementation.
	struct Vector: Decodable {
		let name: String
		let suite: UInt16
		let scheme: UInt16
		let publicKey: HexData
		let did: String
		let lineage: HexData?
		let depth: UInt64
		let authority: String?
		let encoded: HexData
		let reference: HexData
	}

	@Test("Descriptors encode, and are referred to, as in another implementation")
	func matchesKnownEncodingsAndReferences() throws {
		Issue.record("unimplemented")
	}

	@Test("Known encodings decode to the fields they were made from")
	func decodesKnownEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test("A descriptor that breaks one condition of being well formed is rejected")
	func rejectsMalformedDescriptors() throws {
		Issue.record("unimplemented")
	}

	@Test("A suite-0 descriptor is rejected unless it is a genesis without an authority")
	func rejectsOtherSuite0Forms() throws {
		Issue.record("unimplemented")
	}

	@Test("Unknown keys, missing keys and any other encoding of a descriptor are rejected")
	func rejectsOtherEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test("A descriptor that would not be well formed cannot be made")
	func refusesToMakeMalformedDescriptors() throws {
		Issue.record("unimplemented")
	}

	@Test("A genesis starts its lineage, and its successors stay in it")
	func lineageStartsAtTheGenesis() throws {
		Issue.record("unimplemented")
	}

	@Test("A descriptor stored as JSON reads back, and one made malformed there is rejected")
	func survivesJSON() throws {
		Issue.record("unimplemented")
	}
}
