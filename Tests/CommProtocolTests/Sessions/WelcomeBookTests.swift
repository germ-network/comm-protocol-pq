import Testing

@testable import CommProtocol

struct WelcomeBookTests {
	// MARK: Opening

	@Test("A Welcome opens with what it names, and nothing is recorded")
	func opensWelcome() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome to a KeyPackage of another member is discarded, with nothing recorded")
	func discardsUnopenable() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome from an initiator that the contact policy does not admit is disposed of")
	func disposesUnadmitted() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome whose introduction does not parse is disposed of")
	func disposesUnparsableIntroduction() throws {
		Issue.record("unimplemented")
	}

	// MARK: Accepting

	@Test("Accepting gives a session that talks with the founder's, and the introduction")
	func acceptsCurrentKeyPackage() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome that names a replaced KeyPackage is accepted with the record that held it")
	func acceptsReplacedKeyPackage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome to a KeyPackage of an earlier identity key of this member is accepted in its lineage, and refused from another"
	)
	func acceptsAfterOwnSuccession() throws {
		Issue.record("unimplemented")
	}

	@Test("A held Welcome is accepted after the private keys of its KeyPackage are deleted")
	func acceptsAfterKeysAreDeleted() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome is refused once the contact policy no longer admits the initiator, even if it would be held"
	)
	func refusesUnadmitted() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome is refused if a succession replaced the initiator's identity key after it was opened"
	)
	func refusesAfterSuccession() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome that the scheme cannot join is refused")
	func refusesUnjoinable() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome to a group whose leaves are invalid in it, or both of one DID, is refused")
	func refusesInvalidLeaves() throws {
		Issue.record("unimplemented")
	}

	// MARK: Holding

	@Test(
		"A Welcome is held while no monitor has the KeyPackage it names, and accepted once one does"
	)
	func holdsWithoutRecord() throws {
		Issue.record("unimplemented")
	}

	@Test("A Welcome is held while the initiator's key record is missing, unendorsed or stale")
	func holdsWithoutIdentityKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome is held, and not accepted, after a discontinuous change of the initiator's identity key"
	)
	func holdsAfterDiscontinuousChange() throws {
		Issue.record("unimplemented")
	}

	// MARK: Replays

	@Test("A repeat of a Welcome that was accepted, refused or disposed of is discarded")
	func discardsReplays() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A second copy that was opened before the first was accepted or disposed of is refused"
	)
	func refusesSecondCopy() throws {
		Issue.record("unimplemented")
	}

	@Test("A stored book still discards repeats")
	func survivesStorage() throws {
		Issue.record("unimplemented")
	}
}
