import Foundation
import Testing

@testable import CommProtocol

/// Validity of the leaves of a 1:1 session.
struct SeatTests {
	// MARK: Entering

	@Test(
		"Both leaves of a new session are valid with the prejoin credentials of their KeyPackages"
	)
	func acceptsFoundingLeaves() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A leaf's credential type is one the group requires, and that of its descriptor's suite"
	)
	func bindsCredentialType() throws {
		Issue.record("unimplemented")
	}

	@Test("A leaf whose credential does not decode is invalid")
	func rejectsMalformedCredentials() throws {
		Issue.record("unimplemented")
	}

	@Test("A leaf enters only with the key and algorithm that its identity key signed")
	func bindsLeafKeyToCredential() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A credential that names a descriptor but is signed by another identity key is invalid, at entry and in a commit"
	)
	func rejectsForgedCredentials() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A leaf enters in the prejoin context or this session's, not another session's or a bundle's"
	)
	func bindsContextToSession() throws {
		Issue.record("unimplemented")
	}

	@Test("Two leaves with one DID are invalid, also with different descriptors")
	func rejectsSecondLeafOfOneDID() throws {
		Issue.record("unimplemented")
	}

	// MARK: Keeping the credential

	@Test("A first commit that keeps the leaf key is invalid, and a later one is valid")
	func firstCommitChangesLeafKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A leaf moves from key to key under its first credential, but never back to one it held"
	)
	func neverReturnsToEarlierKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A leaf that keeps its key keeps its credential, byte for byte")
	func keptKeyKeepsCredential() throws {
		Issue.record("unimplemented")
	}

	@Test("A commit with a kept credential is still checked for its type and encoding")
	func checksKeptCredential() throws {
		Issue.record("unimplemented")
	}

	// MARK: Replacing the credential

	@Test(
		"A successor's credential for this session and a fresh leaf key replaces the first, in a first commit or a later one"
	)
	func acceptsNewIdentityKey() throws {
		Issue.record("unimplemented")
	}

	@Test("After a replacement, the leaf's later keys chain from the new credential")
	func chainsFromReplacement() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new credential signs the leaf's new key, not the one before, and with the session's algorithm"
	)
	func replacementCertifiesNewKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A new credential for the leaf's current key, or for one it held before, is invalid")
	func replacementNeedsFreshKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A new credential for the same descriptor is invalid")
	func replacesOnlyForNewDescriptor() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new credential in the prejoin context, or for another session or a bundle, is invalid"
	)
	func replacementIsForThisSession() throws {
		Issue.record("unimplemented")
	}

	@Test("A new credential for another DID is invalid")
	func replacementKeepsClaim() throws {
		Issue.record("unimplemented")
	}

	@Test("A new credential moves up in the same lineage, by any number of depths")
	func replacementMovesUpLineage() throws {
		Issue.record("unimplemented")
	}

	// MARK: Resolving

	@Test(
		"A leaf whose descriptor is missing is unresolved, and gets its verdict once it is there"
	)
	func missingDescriptorIsNotInvalid() throws {
		Issue.record("unimplemented")
	}

	@Test("A descriptor other than the one named leaves the leaf unresolved")
	func wrongDescriptorIsNotInvalid() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"What is invalid without its descriptor is invalid at once, and a kept credential needs none"
	)
	func asksOnlyForNeededDescriptors() throws {
		Issue.record("unimplemented")
	}

	// MARK: Storage

	@Test("A stored seat decodes to the same seat, in JSON and in CBOR")
	func survivesStorage() throws {
		Issue.record("unimplemented")
	}
}
