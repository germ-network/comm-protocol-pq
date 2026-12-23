import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct CohortEnvelopeTests {
	/// Frames encoded by another implementation.
	struct Vector: Decodable {
		struct Entry: Decodable {
			let member: UInt64
			let high: UInt64
			let bitmap: HexData?
		}

		struct Given: Decodable {
			struct Item: Decodable {
				let key: HexData
				let host: String
				let expiry: UInt64
			}

			let member: UInt64
			let grants: [Item]
		}

		let name: String
		let seq: UInt64
		let acks: [Entry]
		let content: HexData?
		let thread: HexData?
		let grants: [Given]
		let standingGrant: HexData?
		let encoded: HexData
	}

	@Test("Known encodings decode to the fields they were made from")
	func decodesKnownEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test("A frame with content encodes as in another implementation")
	func matchesKnownEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test("Unknown keys in a frame or an acknowledgement are ignored")
	func ignoresUnknownKeys() throws {
		Issue.record("unimplemented")
	}

	@Test("A frame that breaks one rule of its format is rejected")
	func rejectsMalformedFrames() throws {
		Issue.record("unimplemented")
	}

	@Test("An acknowledgement's bitmap is 1 to 128 bytes, and a thread id is 16")
	func refusesToMakeWrongLengths() {
		Issue.record("unimplemented")
	}
}
