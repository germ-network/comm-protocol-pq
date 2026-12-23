import Foundation
import Testing

@testable import CommProtocol

struct DIDTests {
	@Test("DIDs that differ in bytes differ, even in case or Unicode normalization alone")
	func equalityIsBytewise() throws {
		Issue.record("unimplemented")
	}

	@Test("DIDs sort by their UTF-8 bytes, not as text")
	func orderIsBytewise() throws {
		Issue.record("unimplemented")
	}

	@Test("A DID keeps its bytes when encoded and decoded")
	func codingKeepsBytes() throws {
		Issue.record("unimplemented")
	}

	@Test("An empty DID, or one that is not UTF-8, is refused")
	func refusesWhatIsNotText() throws {
		Issue.record("unimplemented")
	}
}
