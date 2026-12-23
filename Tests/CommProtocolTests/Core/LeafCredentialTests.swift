import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct LeafCredentialTests {
	/// Credentials made by another implementation, one for each context.
	struct Vector: Decodable {
		let name: String
		/// Makes the identity key.
		let seed: HexData
		/// The encoded descriptor of that key.
		let descriptor: HexData
		let contextTag: UInt16
		let contextValue: HexData
		let leafKeyScheme: UInt16
		let leafKey: HexData
		/// The hash that the identity key signs.
		let message: HexData
		let encoded: HexData
	}

	@Test("What an identity key signs matches another implementation, in every context")
	func matchesKnownSignatureInputs() throws {
		Issue.record("unimplemented")
	}

	@Test("Credentials from another implementation decode, verify and encode back")
	func acceptsKnownCredentials() throws {
		Issue.record("unimplemented")
	}

	@Test("A credential verifies only for its own descriptor, context, leaf key and algorithm")
	func signatureIsBoundToWhatItCovers() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A credential is not signed by a key other than its descriptor's, nor by a suite-0 key"
	)
	func refusesToSignForAnotherDescriptor() throws {
		Issue.record("unimplemented")
	}

	@Test("A prejoin context with a value, or an unknown context, is rejected")
	func rejectsUndefinedContexts() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A credential that names a suite-0 descriptor, or something not a reference, is rejected"
	)
	func rejectsOtherReferences() throws {
		Issue.record("unimplemented")
	}

	@Test("Unknown keys, missing keys and any other encoding of a credential are rejected")
	func rejectsOtherEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test("Suite 1 has a CredentialType and suite 0 has none")
	func onlyPostQuantumSuitesHaveCredentialTypes() throws {
		Issue.record("unimplemented")
	}
}
