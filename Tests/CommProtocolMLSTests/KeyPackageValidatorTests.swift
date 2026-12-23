import CommProtocolMLS
import Foundation
import Testing

@testable import CommProtocol

/// KeyPackages here are made with SlimMLS directly, so that each can break one rule.
struct KeyPackageValidatorTests {
	@Test(
		"A valid KeyPackage's contents are what its maker put in, whatever the order of its objects"
	)
	func readsContents() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage with a missing or an altered object isn't valid, whichever of the five it is"
	)
	func needsEveryObject() throws {
		Issue.record("unimplemented")
	}

	@Test("Objects that the KeyPackage doesn't reference change nothing")
	func ignoresOtherObjects() throws {
		Issue.record("unimplemented")
	}

	@Test("A KeyPackage that isn't in the wire format of a published one isn't valid")
	func needsPublishedWireFormat() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage isn't valid if another key signed it, or if its leaf or its outer fields changed since"
	)
	func needsSignature() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage isn't valid unless its leaf supports MLS 1.0, the session's ciphersuite, SlimMLS and its own credential type"
	)
	func needsSessionCapabilities() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A limited lifetime is reported whatever the time, and leaves the KeyPackage no use for a session"
	)
	func reportsLifetime() throws {
		Issue.record("unimplemented")
	}

	@Test("A KeyPackage of another ciphersuite isn't valid")
	func needsSessionCipherSuite() throws {
		Issue.record("unimplemented")
	}

	@Test("A KeyPackage with a malformed HPKE key isn't valid, though the key matches its hash")
	func needsWellFormedKeys() throws {
		Issue.record("unimplemented")
	}

	@Test("Unknown capabilities and extensions don't make a KeyPackage invalid")
	func ignoresUnknownValues() throws {
		Issue.record("unimplemented")
	}

	@Test("The reference is the hash that SlimMLS defines, and needs no objects")
	func computesReference() throws {
		Issue.record("unimplemented")
	}
}
