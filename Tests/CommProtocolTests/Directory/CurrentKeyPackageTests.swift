import Foundation
import Testing

@testable import CommProtocol

struct CurrentKeyPackageTests {
	@Test(
		"A valid record is read, and its counter, CID and format version are pinned"
	)
	func readsCurrentKeyPackage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"After a discontinuous change the KeyPackage is read under the new key"
	)
	func readsAfterDiscontinuousChange() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A record in another repository or path, not signed by the current key, or with a counter out of range is unusable"
	)
	func rejectsRecordsNotOfTheKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A KeyPackage that MLS finds invalid, or whose objects are missing, is unusable"
	)
	func rejectsInvalidKeyPackages() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A lifetime other than the full range is refused"
	)
	func rejectsLimitedLifetimes() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A ciphersuite other than 0x0021 is refused"
	)
	func rejectsOtherCiphersuites() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Capabilities without the credential type that a session requires are refused"
	)
	func rejectsMissingCapabilities() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A leaf credential of another type, context, key algorithm, leaf key or identity key is refused, as is a malformed one"
	)
	func rejectsOtherCredentials() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A relay that is not a hostname makes the record unusable"
	)
	func rejectsMalformedRelays() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A lower counter, or an equal one on another record, is refused against the stored pin, and the pinned record is read again"
	)
	func rejectsReplayedCounters() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A format version below the pinned one is refused"
	)
	func rejectsVersionDowngrade() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"No KeyPackage is read while the key is unendorsed or stale"
	)
	func readsNothingWithoutBinding() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The highest counter is read, in any order, and an unusable record with a higher one neither hides it nor moves the pin"
	)
	func takesHighestCounter() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The counter carries on over a succession, and starts again with a new lineage"
	)
	func countsPerLineage() throws {
		Issue.record("unimplemented")
	}
}
