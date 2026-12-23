import Foundation
import Testing

@testable import CommProtocol

struct ReplacedKeyPackageTests {
	@Test(
		"The current record is usable if it holds the KeyPackage"
	)
	func acceptsCurrentRecord() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A replaced record is usable with a lower counter and format version than the pinned ones, and the same counter as another"
	)
	func acceptsReplacedRecord() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage of an earlier identity key is refused if the change from it was continuous, and unresolvable if not"
	)
	func refusesEarlierKeys() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage of an unknown identity key is unresolvable, and usable once the key record that has it is read"
	)
	func holdsForNewerKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage that no record holds is unresolvable"
	)
	func holdsWithoutRecord() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A record in another repository or at another suite's path, not validly signed or with a malformed relay counts as absent"
	)
	func ignoresInvalidRecords() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage that no session can use, or whose credential the current key it names didn't sign, is refused"
	)
	func refusesUnusableKeyPackages() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome is held while its initiator has no usable, endorsed or accepted key"
	)
	func holdsWithoutBinding() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A stored record reads the same, and is refused once the identity key has a continuous successor"
	)
	func checksStoredRecordAgain() throws {
		Issue.record("unimplemented")
	}
}
