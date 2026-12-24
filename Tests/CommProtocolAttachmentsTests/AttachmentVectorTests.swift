import CommProtocol
import CommProtocolAttachments
import Foundation
import Testing
import VectorSupport

struct AttachmentVectorTests {
	private typealias Attachment = CommProtocol.Attachment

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
		let vectors = try VectorFile.load("attachment", as: [Vector].self)
		#expect(vectors.count == 3)
		for vector in vectors {
			let attachment = try #require(
				Attachment(
					sealHeader: vector.sealHeader.bytes,
					ciphertextDigest: vector.ciphertextDigest.bytes,
					plaintextDigest: vector.plaintextDigest.bytes,
					plaintextLength: vector.plaintextLength,
					contentKey: vector.contentKey.bytes))
			let blob = vector.blob.bytes
			let length = Int(vector.plaintextLength)
			let plaintext = Data((0..<length).map { UInt8($0 % 251) })
			#expect(
				try attachment.open(blob, maxPlaintextLength: length) == plaintext,
				"\(vector.name)")

			let geometry = try attachment.geometry(maxPlaintextLength: length)
			let reader = try attachment.makeReader(
				header: blob.prefix(geometry.headerByteCount),
				maxPlaintextLength: length)
			var digest = AttachmentDigest()
			var prefixDigests: [Data] = []
			for index in 0..<geometry.segmentCount {
				let range = try #require(geometry.ciphertextRange(ofSegment: index))
				let opened = try reader.decrypt(blob[range], ofSegment: index)
				#expect(
					opened
						== plaintext[
							try #require(
								geometry.plaintextRange(
									ofSegment: index))],
					"\(vector.name)")
				digest.update(with: opened)
				prefixDigests.append(digest.bytes)
			}
			#expect(
				prefixDigests == vector.prefixDigests.map(\.bytes), "\(vector.name)"
			)
		}
	}

	@Test("The parts of a blob are where another implementation puts them")
	func laysOutKnownLengths() throws {
		let layouts = try VectorFile.load("attachment-layout", as: [Layout].self)
		#expect(layouts.count == 15)
		for layout in layouts {
			let attachment = try #require(
				Attachment(
					sealHeader: Data(), ciphertextDigest: Data(),
					plaintextDigest: Data(),
					plaintextLength: layout.plaintextLength,
					contentKey: Data(count: 32)))
			let geometry = try attachment.geometry(maxPlaintextLength: .max)
			#expect(geometry.segmentCount == layout.segmentCount, "\(layout.name)")
			#expect(geometry.headerByteCount == layout.headerLength, "\(layout.name)")
			#expect(geometry.objectByteCount == layout.blobLength, "\(layout.name)")
			let first = try #require(geometry.ciphertextRange(ofSegment: 0))
			#expect(
				first.lowerBound == layout.headerLength + layout.paddingLength,
				"\(layout.name)")
			#expect(first.count == layout.firstSegmentLength, "\(layout.name)")
			let last = try #require(
				geometry.ciphertextRange(ofSegment: layout.segmentCount - 1))
			#expect(last.upperBound == layout.blobLength, "\(layout.name)")
		}
	}
}
