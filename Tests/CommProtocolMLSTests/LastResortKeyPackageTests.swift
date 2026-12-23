import CommProtocol
import Foundation
import Testing

@testable import CommProtocolMLS

/// Uses no internal declaration of `CommProtocol`, as the session scheme can't either.
struct LastResortKeyPackageTests {
	@Test("A KeyPackage made here is published, read back from its record and pinned")
	func passesTheDirectory() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A replacement is read in place of the KeyPackage before it, and shares no key with it"
	)
	func replacesKeyPackage() throws {
		Issue.record("unimplemented")
	}

	@Test("A reader refuses a KeyPackage whose credential another identity key signed")
	func refusesOtherIdentity() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The credential is encoded as the spec's struct, with the credential type of its suite"
	)
	func encodesCredential() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Capabilities list what a session needs and one GREASE value each, and the extensions have one that the leaf lists"
	)
	func listsCapabilities() throws {
		Issue.record("unimplemented")
	}

	@Test("Nothing is made for a key that isn't the descriptor's, or for suite 0")
	func refusesOtherKeys() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage read from the directory admits its owner to a group that requires the protocol's credential type, with only what the owner stored"
	)
	func foundsGroup() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A commit that changes the leaf key is valid only if the key before it signed the framing"
	)
	func framesWithPreviousKey() throws {
		Issue.record("unimplemented")
	}
}
