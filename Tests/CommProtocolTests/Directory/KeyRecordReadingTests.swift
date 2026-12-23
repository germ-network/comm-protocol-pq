import Foundation
import Testing

@testable import CommProtocol

struct KeyRecordReadingTests {
	@Test(
		"At first contact a valid record is accepted, and its key, counter, CID, version and rev are pinned"
	)
	func acceptsFirstContact() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A record of another repository, DID, claim or path, or without a good signature, is unusable"
	)
	func rejectsRecordsNotOfTheDID() throws {
		Issue.record("unimplemented")
	}

	@Test("A record of a suite-0 key is unusable, also over a post-quantum pin")
	func rejectsSuiteDowngrade() throws {
		Issue.record("unimplemented")
	}

	@Test("A malformed hop, or one that does not lead to the next, makes the record unusable")
	func rejectsBrokenChains() throws {
		Issue.record("unimplemented")
	}

	@Test("At first contact the hops are not verified, so an invalid one does no harm")
	func ignoresInvalidHopsAtFirstContact() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A later record of the same key moves the pin, but an older commit does not lower its rev"
	)
	func followsTheSameKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A lower counter, or an equal one on another record, is refused in the pinned lineage"
	)
	func rejectsReplayedCounters() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A later record can raise the pinned format version, and a lower one is then refused"
	)
	func rejectsVersionDowngrade() throws {
		Issue.record("unimplemented")
	}

	@Test("An equal or lower depth in the pinned lineage is a rollback, whatever its counter")
	func rejectsRollback() throws {
		Issue.record("unimplemented")
	}

	@Test("Valid, endorsed hops from the pinned key keep the change continuous, however many")
	func acceptsSuccessors() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Keys followed from the pin on stay predecessors after their hops are trimmed, and no key before it is one"
	)
	func remembersPredecessors() throws {
		Issue.record("unimplemented")
	}

	@Test("A missing or invalid hop from the pinned key makes the change discontinuous")
	func reportsBrokenContinuity() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A discontinuous change within the lineage keeps its counters, supersedes nothing and forgets the predecessors"
	)
	func keepsLineageStateOnDiscontinuity() throws {
		Issue.record("unimplemented")
	}

	@Test("An unendorsed hop holds the change, and the pin stays")
	func holdsUnendorsedSuccessors() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A held change is accepted once endorsed, and has no predecessors if the reader stops waiting"
	)
	func releasesHeldSuccessors() throws {
		Issue.record("unimplemented")
	}

	@Test("A change within the lineage passes under a far-future rev, which stays pinned")
	func ignoresRevisionWithinTheLineage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new lineage at a later rev is discontinuous, and starts with its own counters and version and no predecessors"
	)
	func followsNewLineage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new lineage at an equal or earlier rev is stale, and accepting it lowers the pinned rev"
	)
	func reportsStaleLineage() throws {
		Issue.record("unimplemented")
	}

	@Test("A superseded lineage is refused at any rev, also after a stale one was accepted")
	func rejectsSupersededLineages() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The hop from a pinned classical key makes the change to the first post-quantum key continuous"
	)
	func followsClassicalKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A classical pin has no rev, so no new lineage is stale to it")
	func acceptsAnyRevisionOverClassicalPin() throws {
		Issue.record("unimplemented")
	}

	@Test("A change held from a classical key already rules out the classical key")
	func remembersHeldPostQuantumKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A pin of another DID makes no record usable")
	func rejectsPinOfAnotherDID() throws {
		Issue.record("unimplemented")
	}

	@Test("Of one lineage the highest counter is read, in any order and at any rev")
	func takesHighestCounter() throws {
		Issue.record("unimplemented")
	}

	@Test("Of two records with one counter in a lineage, the one at the later rev is read")
	func takesLatestRevisionOfOneCounter() throws {
		Issue.record("unimplemented")
	}

	@Test("Between lineages the later rev is read, in any order and with any counters")
	func takesLatestRevisionBetweenLineages() throws {
		Issue.record("unimplemented")
	}

	@Test("An old record in a late commit does not speak for its lineage")
	func comparesLineagesByTheirNewestRecords() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A record from several commits is pinned at the latest, and a full tie does not depend on the order"
	)
	func takesLatestCommitOfOneRecord() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A refused record, whatever its counter and rev, does not hide another"
	)
	func skipsRefusedRecords() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A stale lineage later than every other record is reported, and an earlier one is passed over"
	)
	func comparesStaleLineagesByRevision() throws {
		Issue.record("unimplemented")
	}

	@Test("A held successor is not dropped for an older record of the pinned key")
	func holdsDespiteOlderRecords() throws {
		Issue.record("unimplemented")
	}
}
