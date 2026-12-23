import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct ContentTests {
	/// Contents encoded and referenced by another implementation.
	struct Vector: Decodable {
		struct External: Decodable {
			let sealHeader: HexData
			let ciphertextDigest: HexData
			let plaintextDigest: HexData
			let plaintextLength: UInt64
			let contentKey: HexData
		}

		struct Params: Decodable {
			struct Checkpoint: Decodable {
				let segment: UInt64
				let prefixDigest: HexData
			}

			let durationMs: UInt64
			let checkpoints: [Checkpoint]
		}

		let name: String
		let cohort: [String]
		let sender: String
		let salt: HexData
		let sentAt: UInt64
		let type: UInt64
		let disposition: UInt64
		let content: HexData?
		let external: External?
		let params: Params?
		let inReplyTo: HexData?
		let replaces: HexData?
		let fallback: String?
		/// Whether it holds something this version doesn't model, and so can't encode again.
		let isFromLaterVersion: Bool
		let encoded: HexData
		let reference: HexData
	}

	@Test("Known encodings decode to the fields they were made from")
	func decodesKnownEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test("A content encodes as in another implementation")
	func matchesKnownEncodings() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A reference covers the cohort, the sender and the exact bytes received, unknown keys too"
	)
	func matchesKnownReferences() throws {
		Issue.record("unimplemented")
	}

	@Test("Unknown keys are ignored at every level")
	func ignoresUnknownKeys() throws {
		Issue.record("unimplemented")
	}

	@Test("A content that breaks one rule of its format is rejected")
	func rejectsMalformedContents() throws {
		Issue.record("unimplemented")
	}

	@Test("An audio body needs an attachment and has no content")
	func rejectsWrongAudioBodies() throws {
		Issue.record("unimplemented")
	}

	@Test("Text that is missing or not UTF-8, and an unknown type, leave the fallback to show")
	func keepsWhatItCannotRender() throws {
		Issue.record("unimplemented")
	}

	@Test("An unknown disposition is a message")
	func rendersUnknownDispositions() throws {
		Issue.record("unimplemented")
	}

	@Test("Salts, attachment keys and references of a wrong length are refused")
	func refusesToMakeWrongLengths() {
		Issue.record("unimplemented")
	}
}
