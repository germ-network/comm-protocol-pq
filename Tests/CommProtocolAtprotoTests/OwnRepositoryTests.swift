import AtprotoClient
import AtprotoTypes
import AtprotoTypesVerify
import CommProtocol
import Foundation
import Testing

@testable import CommProtocolAtproto

struct OwnRepositoryTests {
	@Test("Each collection is listed to the last page, and the records keep their suites")
	func listsRecords() async throws {
		Issue.record("unimplemented")
	}

	@Test("The declaration's key is read, and no declaration gives none")
	func readsDeclaredKey() async throws {
		Issue.record("unimplemented")
	}

	@Test("A declaration without a readable key still counts as one")
	func reportsMalformedDeclaration() async throws {
		Issue.record("unimplemented")
	}

	@Test("A record of an unsupported suite, or a malformed one of a newer format, is newer")
	func reportsNewerRecords() async throws {
		Issue.record("unimplemented")
	}

	@Test("A malformed record of this format, or one whose key is no suite, is only left out")
	func leavesOutMalformedRecords() async throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A write creates records at free paths and updates those at occupied ones, in one call"
	)
	func createsAndUpdates() async throws {
		Issue.record("unimplemented")
	}

	@Test("A write names the commit that was current before the records were read")
	func guardsAgainstChanges() async throws {
		Issue.record("unimplemented")
	}

	@Test("A plan's records and declaration are written to their paths with their types")
	func appliesPlan() async throws {
		Issue.record("unimplemented")
	}

	@Test("A change to the repository after it was read is reported as one")
	func reportsChangedRepository() async throws {
		Issue.record("unimplemented")
	}

	@Test("Any other error from the call passes through")
	func passesOtherErrorsThrough() async throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A plan is made over the records this write read, and names the commit read before them"
	)
	func plansOverRecordsItRead() async throws {
		Issue.record("unimplemented")
	}

	@Test("An error from planning writes nothing")
	func writesNothingWithoutPlan() async throws {
		Issue.record("unimplemented")
	}

	@Test("A plan for another DID is refused before anything is written")
	func refusesOtherAccount() async throws {
		Issue.record("unimplemented")
	}
}
