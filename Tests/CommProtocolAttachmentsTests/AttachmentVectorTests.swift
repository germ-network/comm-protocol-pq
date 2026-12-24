import CommProtocolAttachments
import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct AttachmentVectorTests {
	private struct Vector: Decodable {
		let name: String
		/// Of a plaintext whose byte `i` is `i mod 251`.
		let plaintextLength: UInt64
		let contentKey: HexData
		let sealHeader: HexData
		let ciphertextDigest: HexData
		let plaintextDigest: HexData
		/// The digest of the plaintext through the end of each segment.
		let prefixDigests: [HexData]
		let blob: HexData
	}

	private struct Layout: Decodable {
		let name: String
		let plaintextLength: UInt64
		let segmentCount: UInt64
		let headerLength: Int
		let paddingLength: Int
		let firstSegmentLength: Int
		let blobLength: Int
	}

	@Test("A blob sealed by another implementation opens, whole and segment by segment")
	func opensKnownBlobs() throws {
		Issue.record("unimplemented")
	}

	@Test("The parts of a blob are where another implementation puts them")
	func laysOutKnownLengths() throws {
		Issue.record("unimplemented")
	}
}
