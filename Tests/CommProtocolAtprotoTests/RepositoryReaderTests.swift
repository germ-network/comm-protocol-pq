import AtprotoTypes
import AtprotoTypesVerify
import AtprotoTypesVerifyMocks
import CommProtocol
import Crypto
import Foundation
import Testing

@testable import CommProtocolAtproto

struct RepositoryReaderTests {
	@Test("Each kind of record is read from its path, with its CID and the commit's rev")
	func readsProvenRecords() throws {
		Issue.record("unimplemented")
	}

	@Test("A proof that the repository has no such record gives none")
	func readsAbsence() throws {
		Issue.record("unimplemented")
	}

	@Test("A proof with a changed or missing block is refused")
	func refusesTamperedProof() throws {
		Issue.record("unimplemented")
	}

	@Test("A proof from another DID's repository is refused, though the same key signed it")
	func refusesOtherRepository() throws {
		Issue.record("unimplemented")
	}

	@Test("A commit that the document's signing key didn't sign is refused")
	func refusesOtherSigningKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A commit whose rev is not a TID is refused")
	func refusesInvalidRevision() throws {
		Issue.record("unimplemented")
	}

	@Test("A document whose id differs from the DID, even in case alone, is refused")
	func refusesOtherDocument() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A DID maps to the same atproto DID, and one with a method atproto doesn't use to none"
	)
	func convertsDID() throws {
		Issue.record("unimplemented")
	}

	@Test("A proven record without the fields of its type counts as absent")
	func readsMalformedRecordAsAbsent() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A record whose text starts with a byte order mark counts as absent, not as one without it"
	)
	func refusesLossyText() throws {
		Issue.record("unimplemented")
	}
}

/// A did:plc whose signing key was rotated.
struct RotatedKeyTests {
	@Test("A reader made from a log checks proofs under the log's latest signing key")
	func readsUnderLatestKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The log of another DID, one with a forged operation, or any log for a did:web is refused"
	)
	func refusesInvalidLog() throws {
		Issue.record("unimplemented")
	}

	@Test("A commit under any earlier key is accepted for a replaced KeyPackage record")
	func acceptsEarlierKeysForReplacedKeyPackage() throws {
		Issue.record("unimplemented")
	}

	@Test("A commit under the current key is accepted for a replaced KeyPackage record")
	func acceptsCurrentKeyForReplacedKeyPackage() throws {
		Issue.record("unimplemented")
	}

	@Test("A commit under an earlier key is refused for every current record")
	func refusesEarlierKeyForCurrentRecords() throws {
		Issue.record("unimplemented")
	}

	@Test("A commit under a key that only a nullified operation names is refused")
	func refusesNullifiedKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A DID that has only a document offers no earlier key")
	func refusesEarlierKeyWithoutLog() throws {
		Issue.record("unimplemented")
	}

	@Test("A proof that an earlier key signed can show that there is no such record")
	func readsAbsenceUnderEarlierKey() throws {
		Issue.record("unimplemented")
	}

	@Test("A tampered proof is refused for a replaced KeyPackage record under every key")
	func refusesTamperedProofUnderEarlierKey() throws {
		Issue.record("unimplemented")
	}
}
