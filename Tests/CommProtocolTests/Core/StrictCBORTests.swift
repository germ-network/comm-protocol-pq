import Foundation
import Testing

@testable import CommProtocol

struct StrictCBORTests {
	@Test("Integer-keyed maps encode in the order of their encoded keys, and decode back")
	func integerKeyedMapsRoundTrip() throws {
		Issue.record("unimplemented")
	}

	@Test("Encodings that are not deterministic are rejected")
	func rejectsNonDeterministicEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test("Input that is not exactly one well-formed item is rejected")
	func rejectsMalformedInput() throws {
		Issue.record("unimplemented")
	}

	@Test("A text key is rejected, even one that spells a field's name")
	func rejectsTextKeys() throws {
		Issue.record("unimplemented")
	}

	@Test("A text string is rejected where bytes are expected")
	func rejectsTextForBytes() throws {
		Issue.record("unimplemented")
	}

	@Test("A map, or an array of another length, is rejected where an array is expected")
	func rejectsOtherShapesForArray() throws {
		Issue.record("unimplemented")
	}

	@Test("An unknown integer key is ignored")
	func ignoresUnknownIntegerKeys() throws {
		Issue.record("unimplemented")
	}

	@Test("Integers up to 2^64 - 1 survive a round trip")
	func integersRoundTripToTheirMaximum() throws {
		Issue.record("unimplemented")
	}

	@Test("A slice of a larger buffer decodes, and decoded bytes start at index 0")
	func decodesSlices() throws {
		Issue.record("unimplemented")
	}

	@Test("A canonical object is rejected if anything in it is not modelled")
	func canonicalRejectsUnmodelledContent() throws {
		Issue.record("unimplemented")
	}

	@Test("A wire type stored as JSON reads back")
	func wireTypesSurviveJSON() throws {
		Issue.record("unimplemented")
	}
}
