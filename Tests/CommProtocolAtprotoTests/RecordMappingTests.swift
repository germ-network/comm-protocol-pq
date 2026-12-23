import AtprotoTypes
import AtprotoTypesVerify
import CommProtocol
import Foundation
import Testing

@testable import CommProtocolAtproto

struct RecordMappingTests {
	@Test("A written record has the type and exactly the fields that its lexicon requires")
	func writesLexiconFields() throws {
		Issue.record("unimplemented")
	}

	@Test("A record that is written and read, as DAG-CBOR or as JSON, is the same")
	func roundTrips() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Every signature field counts, also those of unknown versions, and no other name does"
	)
	func readsSignatureFields() throws {
		Issue.record("unimplemented")
	}

	@Test("A record with a missing field, or one of another type, is malformed")
	func refusesMalformedRecords() throws {
		Issue.record("unimplemented")
	}

	@Test("A record with a negative counter or an empty DID is malformed")
	func refusesUnrepresentableFields() throws {
		Issue.record("unimplemented")
	}

	@Test("A record without a version-1 signature is read, for its signature check to refuse")
	func readsUnsignedRecord() throws {
		Issue.record("unimplemented")
	}

	@Test("Fields that no known signature covers are ignored")
	func ignoresUnknownFields() throws {
		Issue.record("unimplemented")
	}
}
