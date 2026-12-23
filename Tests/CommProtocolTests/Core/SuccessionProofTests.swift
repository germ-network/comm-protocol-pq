import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct SuccessionProofTests {
	/// Proofs made by another implementation.
	struct Vector: Decodable {
		let name: String
		/// Makes the key that hands off.
		let fromSeed: HexData
		/// The encoded descriptor of that key.
		let fromDescriptor: HexData
		/// Makes the key that takes over.
		let toSeed: HexData
		let toDescriptor: HexData
		/// The hash that both keys sign.
		let message: HexData
		let encoded: HexData
		let proofHash: HexData
	}

	@Test("What both keys sign, and the proof hash, match another implementation")
	func matchesKnownMessagesAndHashes() throws {
		Issue.record("unimplemented")
	}

	@Test("Proofs from another implementation decode, are valid and encode back")
	func acceptsKnownProofs() throws {
		Issue.record("unimplemented")
	}

	@Test("A proof signed here is valid, from a genesis, a successor or a suite-0 descriptor")
	func signsValidProofs() throws {
		Issue.record("unimplemented")
	}

	@Test("A proof is not valid for a descriptor other than the two it names")
	func isValidOnlyForTheDescriptorsItNames() throws {
		Issue.record("unimplemented")
	}

	@Test("A successor that names another lineage, or none, is rejected")
	func successorStaysInTheLineage() throws {
		Issue.record("unimplemented")
	}

	@Test("A successor at any depth but the next is rejected")
	func successorIsOneDeeper() throws {
		Issue.record("unimplemented")
	}

	@Test("A successor that claims another identity is rejected")
	func successorKeepsTheClaim() throws {
		Issue.record("unimplemented")
	}

	@Test("A suite-0 descriptor is not a successor of any other")
	func suite0IsNeverASuccessor() throws {
		Issue.record("unimplemented")
	}

	@Test("A proof without a good signature by each of its two keys is rejected")
	func needsBothSignatures() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A proof is not made with another descriptor's key, nor for a descriptor that does not follow"
	)
	func refusesToSignInvalidSuccessions() throws {
		Issue.record("unimplemented")
	}

	@Test("Unknown keys, missing keys and any other encoding of a proof are rejected")
	func rejectsOtherEncodings() throws {
		Issue.record("unimplemented")
	}
}
