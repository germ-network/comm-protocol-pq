import Foundation
import Testing

@testable import CommProtocol

/// Only suite 1 is ever published, so where a migration needs an older suite, suite 0 stands in
/// for it.
struct RecordWritePlanTests {
	// MARK: An identity key

	@Test("A lineage's first write creates a signed key record and KeyPackage record")
	func publishesGenesis() throws {
		Issue.record("unimplemented")
	}

	@Test("A succession writes both records, with higher counters")
	func publishesSuccessor() throws {
		Issue.record("unimplemented")
	}

	@Test("A publication needs valid hops that lead to its key, and at least the newest one")
	func refusesBrokenSuccession() throws {
		Issue.record("unimplemented")
	}

	@Test("A key can't be published over one of its lineage that it doesn't succeed")
	func refusesToRollBack() throws {
		Issue.record("unimplemented")
	}

	@Test("A new lineage can be published over another, and starts its own counters")
	func startsNewLineage() throws {
		Issue.record("unimplemented")
	}

	@Test("A lineage that another one replaced can't be published again over it")
	func refusesReplacedLineage() throws {
		Issue.record("unimplemented")
	}

	// MARK: The declaration

	@Test("The first post-quantum key is published under the declared key, with its hop")
	func publishesUnderDeclaredKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A new lineage goes out in one write with the declaration it is rooted at")
	func publishesNewDeclaration() throws {
		Issue.record("unimplemented")
	}

	@Test("While there is a declaration, new or published, the hops start from its key")
	func refusesToDropDeclaredKey() throws {
		Issue.record("unimplemented")
	}

	// MARK: A KeyPackage

	@Test("Replacing a KeyPackage leaves the key record and its counter alone")
	func replacesKeyPackage() throws {
		Issue.record("unimplemented")
	}

	@Test("A KeyPackage is replaced only under the published identity key")
	func refusesKeyPackageOfUnpublishedKey() throws {
		Issue.record("unimplemented")
	}

	// MARK: Counters and versions

	@Test("Counters exceed both the stored ones and those of the lineage's valid records")
	func countersExceedPublishedOnes() throws {
		Issue.record("unimplemented")
	}

	@Test("The counter of a record that the lineage's key did not sign is ignored")
	func ignoresCountersOfInvalidRecords() throws {
		Issue.record("unimplemented")
	}

	@Test("The highest counter can be used, and nothing after it")
	func refusesExhaustedCounters() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Nothing is written to a repository with a record of a newer format or suite"
	)
	func refusesToReplaceNewerFormat() throws {
		Issue.record("unimplemented")
	}

	// MARK: A suite migration

	@Test("Each write of a migration carries both suites, the newer with the higher counters")
	func migrationWritesBothSuites() throws {
		Issue.record("unimplemented")
	}

	@Test("The newer suite's successions keep the hop from the older suite's key")
	func migrationKeepsLinkingHop() throws {
		Issue.record("unimplemented")
	}

	@Test("A KeyPackage can't be replaced in one suite of two")
	func refusesPartialMigrationWrite() throws {
		Issue.record("unimplemented")
	}

	@Test("Publishing the newer suite alone deletes the older suite's records")
	func endsMigration() throws {
		Issue.record("unimplemented")
	}

	@Test("Publishing the older suite alone is refused once the newer is published")
	func refusesToLeaveNewerSuite() throws {
		Issue.record("unimplemented")
	}
}
