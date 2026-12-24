import CommProtocolAttachments
import Crypto
import Foundation
import RAAE
import SEAL
import Testing

@testable import CommProtocol

struct AttachmentSealingTests {
	private typealias Attachment = CommProtocol.Attachment

	private static func plaintext(_ length: Int) -> Data {
		Data((0..<length).map { UInt8($0 % 251) })
	}

	/// The `LH` of [RAAE] under HKDF-SHA-256, by its definition.
	private static func longHash(_ data: Data) -> Data {
		Data(
			HMAC<SHA256>.authenticationCode(
				for: data, using: SymmetricKey(data: Data("raAE-LP-v1".utf8))))
	}

	private static func scheme() throws -> SEALAttachment {
		try SEALAttachment(aeadID: 0x0002, kdfID: 0x0001)
	}

	private static func flipping(_ offset: Int, of data: Data) -> Data {
		var data = Data(data)
		data[offset] ^= 1
		return data
	}

	private func changing(
		_ attachment: Attachment, sealHeader: Data? = nil, ciphertextDigest: Data? = nil,
		plaintextDigest: Data? = nil, plaintextLength: UInt64? = nil,
		contentKey: Data? = nil
	) throws -> Attachment {
		try #require(
			Attachment(
				sealHeader: sealHeader ?? attachment.sealHeader,
				ciphertextDigest: ciphertextDigest ?? attachment.ciphertextDigest,
				plaintextDigest: plaintextDigest ?? attachment.plaintextDigest,
				plaintextLength: plaintextLength ?? attachment.plaintextLength,
				contentKey: contentKey ?? attachment.contentKey))
	}

	private func reader(of blob: Data, for attachment: Attachment) throws
		-> SEALAttachmentReader
	{
		let geometry = try attachment.geometry(maxPlaintextLength: .max)
		return try attachment.makeReader(
			header: blob.prefix(geometry.headerByteCount), maxPlaintextLength: .max)
	}

	private func segment(
		_ index: UInt64, of blob: Data, for attachment: Attachment
	) throws -> Data {
		let geometry = try attachment.geometry(maxPlaintextLength: .max)
		return Data(blob[try #require(geometry.ciphertextRange(ofSegment: index))])
	}

	/// Another object of the same length, as anyone who can open the attachment could seal it.
	private func substitute(for attachment: Attachment) throws -> SealedAttachment {
		try Self.scheme().seal(
			Data(count: Int(attachment.plaintextLength)),
			cek: SymmetricKey(data: attachment.contentKey),
			globalAssociatedData: attachment.plaintextDigest)
	}

	@Test(
		"A sealed plaintext opens, whole and segment by segment",
		arguments: [0, 1, 65_360, 65_361, 200_000])
	func roundTrips(length: Int) throws {
		let plaintext = Self.plaintext(length)
		let (attachment, blob) = try Attachment.seal(plaintext)
		#expect(try attachment.open(blob, maxPlaintextLength: length) == plaintext)

		let reader = try reader(of: blob, for: attachment)
		var opened = Data()
		for index in 0..<reader.geometry.segmentCount {
			opened += try reader.decrypt(
				try segment(index, of: blob, for: attachment), ofSegment: index)
		}
		#expect(opened == plaintext)
	}

	@Test("The attachment describes the blob and the plaintext")
	func attachmentDescribesBlob() throws {
		let plaintext = Self.plaintext(100_000)
		let (attachment, blob) = try Attachment.seal(plaintext)
		#expect(attachment.sealHeader == blob.prefix(96))
		#expect(attachment.ciphertextDigest == Self.longHash(blob))
		#expect(attachment.plaintextDigest == Self.longHash(plaintext))
		#expect(attachment.plaintextLength == 100_000)
		#expect(attachment.contentKey.count == 32)
		let geometry = try attachment.geometry(maxPlaintextLength: 100_000)
		#expect(geometry.objectByteCount == blob.count)
	}

	@Test("Each sealing has a key and a salt of its own")
	func sealsAfresh() throws {
		let plaintext = Self.plaintext(100)
		let first = try Attachment.seal(plaintext)
		let second = try Attachment.seal(plaintext)
		#expect(first.attachment.contentKey != second.attachment.contentKey)
		#expect(
			first.attachment.sealHeader.prefix(32)
				!= second.attachment.sealHeader.prefix(32))
		#expect(first.blob != second.blob)
	}

	@Test("An attachment that went through a message opens the same blob again")
	func opensAfterMessage() throws {
		let plaintext = Self.plaintext(100_000)
		let (attachment, blob) = try Attachment.seal(plaintext)
		let content = try #require(
			Content(
				salt: Data(count: 16), sentAt: 1,
				body: Body(.audio(attachment, nil), disposition: .render)))
		let received = try StrictCBOR.decode(
			Content.self, from: try StrictCBOR.encode(content))
		guard case .audio(let receivedAttachment, _) = received.body.media else {
			Issue.record("not audio")
			return
		}
		for _ in 0..<2 {
			#expect(
				try receivedAttachment.open(blob, maxPlaintextLength: 100_000)
					== plaintext)
		}
	}

	@Test("One segment opens from the header and its own bytes")
	func opensOneSegment() throws {
		let plaintext = Self.plaintext(200_000)
		let (attachment, blob) = try Attachment.seal(plaintext)
		let geometry = try attachment.geometry(maxPlaintextLength: 200_000)
		#expect(geometry.segmentCount == 4)
		let bytes = blob[try #require(geometry.ciphertextRange(ofSegment: 2))]

		let reader = try attachment.makeReader(
			header: blob.prefix(geometry.headerByteCount), maxPlaintextLength: 200_000)
		let range = try #require(geometry.plaintextRange(ofSegment: 2))
		#expect(try reader.decrypt(bytes, ofSegment: 2) == plaintext[range])
	}

	@Test("Slices of data are sealed and opened like copies")
	func takesSlices() throws {
		let padded = Data(count: 5) + Self.plaintext(100_000) + Data(count: 5)
		let plaintext = padded.dropFirst(5).dropLast(5)
		let (attachment, blob) = try Attachment.seal(plaintext)
		#expect(attachment.plaintextDigest == Self.longHash(Data(plaintext)))

		let slice = (Data(count: 7) + blob + Data(count: 7)).dropFirst(7).dropLast(7)
		#expect(slice.startIndex == 7)
		#expect(try attachment.open(slice, maxPlaintextLength: 100_000) == plaintext)

		let geometry = try attachment.geometry(maxPlaintextLength: 100_000)
		let reader = try attachment.makeReader(
			header: slice.prefix(geometry.headerByteCount), maxPlaintextLength: 100_000)
		var digest = AttachmentDigest()
		for index in 0..<geometry.segmentCount {
			let range = try #require(geometry.ciphertextRange(ofSegment: index))
			let opened = try reader.decrypt(
				slice.dropFirst(range.lowerBound).prefix(range.count),
				ofSegment: index)
			digest.update(with: (Data(count: 3) + opened).dropFirst(3))
		}
		#expect(digest.bytes == attachment.plaintextDigest)
	}

	@Test("A blob with any other bytes or length is not the one named")
	func refusesAlteredBlob() throws {
		let (attachment, blob) = try Attachment.seal(Self.plaintext(100_000))
		let geometry = try attachment.geometry(maxPlaintextLength: 100_000)
		func refuses(
			_ blob: Data, _ attachment: Attachment,
			sourceLocation: SourceLocation = #_sourceLocation
		) {
			#expect(throws: AttachmentError.wrongBlob, sourceLocation: sourceLocation) {
				try attachment.open(blob, maxPlaintextLength: 100_000)
			}
		}
		for offset in [0, 32, 64, 96, geometry.headerByteCount, blob.count - 1] {
			refuses(Self.flipping(offset, of: blob), attachment)
		}
		refuses(try Attachment.seal(Self.plaintext(100_000)).blob, attachment)
		for other in [blob + [0], blob.dropLast(), Data()] {
			refuses(other, attachment)
			// Only the length is wrong here.
			refuses(
				other,
				try changing(attachment, ciphertextDigest: Self.longHash(other)))
		}
	}

	@Test("A blob with a padded slot opens, and one with altered padding is not the one named")
	func checksPadding() throws {
		// The shortest plaintext for which no segment count fills the slot.
		let length = 89_129_009
		let (attachment, blob) = try Attachment.seal(Data(count: length))
		let geometry = try attachment.geometry(maxPlaintextLength: length)
		let first = try #require(geometry.ciphertextRange(ofSegment: 0))
		let padding = geometry.headerByteCount..<first.lowerBound
		#expect(padding.count == 48)
		#expect(blob[padding] == Data(count: 48))
		#expect(
			try attachment.open(blob, maxPlaintextLength: length) == Data(count: length)
		)

		let altered = Self.flipping(padding.lowerBound, of: blob)
		#expect(throws: AttachmentError.wrongBlob) {
			try attachment.open(altered, maxPlaintextLength: length)
		}
		for blob in [blob, altered] {
			let reader = try reader(of: blob, for: attachment)
			for index in [0, geometry.segmentCount - 1] {
				let range = try #require(geometry.plaintextRange(ofSegment: index))
				#expect(
					try reader.decrypt(
						try segment(index, of: blob, for: attachment),
						ofSegment: index) == Data(count: range.count))
			}
		}
	}

	@Test("An altered or moved segment doesn't open")
	func refusesAlteredSegment() throws {
		let (attachment, blob) = try Attachment.seal(Self.plaintext(200_000))
		let reader = try reader(of: blob, for: attachment)
		// Both are full, so only their contents tell them apart.
		let second = try segment(1, of: blob, for: attachment)
		let third = try segment(2, of: blob, for: attachment)
		#expect(second.count == third.count)
		let refused: [(Data, UInt64)] = [
			(Self.flipping(0, of: second), 1), (Self.flipping(65_535, of: second), 1),
			(second.dropLast(), 1), (second + [0], 1), (Data(), 1),
			(second, 2), (third, 1), (second, 4), (second, .max),
		]
		for (bytes, index) in refused {
			#expect(throws: SEALError.segmentNotInVerifiedSet(index)) {
				try reader.decrypt(bytes, ofSegment: index)
			}
		}
		#expect(throws: Never.self) { try reader.decrypt(second, ofSegment: 1) }
	}

	@Test(
		"Another object sealed under the same key is refused, with its header or with the right one"
	)
	func refusesSubstituteFromKeyHolder() throws {
		let plaintext = Self.plaintext(100_000)
		let (attachment, blob) = try Attachment.seal(plaintext)
		let other = try substitute(for: attachment)
		let headerLength = try attachment.geometry(maxPlaintextLength: 100_000)
			.headerByteCount
		let header = other.object.prefix(headerLength)
		let spliced = attachment.sealHeader + header.dropFirst(96)
		for header in [header, spliced] {
			#expect(throws: SEALError.snapshotMismatch) {
				try attachment.makeReader(
					header: header, maxPlaintextLength: 100_000)
			}
		}

		let reader = try reader(of: blob, for: attachment)
		for index in 0..<reader.geometry.segmentCount {
			let bytes = try segment(index, of: other.object, for: attachment)
			#expect(throws: SEALError.segmentNotInVerifiedSet(index)) {
				try reader.decrypt(bytes, ofSegment: index)
			}
		}
	}

	@Test("A blob that matches its digest but not `sealHeader` is refused")
	func checksAgainstSealHeader() throws {
		let (attachment, blob) = try Attachment.seal(Self.plaintext(100_000))
		let headerLength = try attachment.geometry(maxPlaintextLength: 100_000)
			.headerByteCount
		let other = try substitute(for: attachment).object
		func open(_ blob: Data) throws -> Data {
			try changing(attachment, ciphertextDigest: Self.longHash(blob))
				.open(blob, maxPlaintextLength: 100_000)
		}
		#expect(throws: SEALError.snapshotMismatch) { try open(other) }
		#expect(throws: SEALError.snapshotMismatch) {
			try open(attachment.sealHeader + other.dropFirst(96))
		}
		#expect(throws: SEALError.segmentNotInVerifiedSet(0)) {
			try open(blob.prefix(headerLength) + other.dropFirst(headerLength))
		}
	}

	@Test(
		"A wrong commitment, key, plaintext digest or header size is refused before any segment opens"
	)
	func refusesWrongCommitment() throws {
		let (attachment, blob) = try Attachment.seal(Self.plaintext(100_000))
		let headerLength = try attachment.geometry(maxPlaintextLength: 100_000)
			.headerByteCount
		let header = blob.prefix(headerLength)
		let sealHeader = attachment.sealHeader
		let mismatched = [
			// The salt, and then the commitment itself.
			try changing(attachment, sealHeader: Self.flipping(0, of: sealHeader)),
			try changing(attachment, sealHeader: Self.flipping(32, of: sealHeader)),
			try changing(
				attachment, contentKey: Self.flipping(0, of: attachment.contentKey)),
			try changing(
				attachment,
				plaintextDigest: Self.flipping(0, of: attachment.plaintextDigest)),
			try changing(attachment, plaintextDigest: Data()),
		]
		for attachment in mismatched {
			#expect(throws: PayloadSchedule.CommitmentError.commitmentMismatch) {
				try attachment.makeReader(
					header: header, maxPlaintextLength: 100_000)
			}
			#expect(throws: PayloadSchedule.CommitmentError.commitmentMismatch) {
				try attachment.open(blob, maxPlaintextLength: 100_000)
			}
		}
		for sealHeader in [sealHeader.dropLast(), sealHeader + [0], Data()] {
			let attachment = try changing(attachment, sealHeader: sealHeader)
			let error = SEALError.referenceByteCountMismatch(
				expected: 96, got: sealHeader.count)
			#expect(throws: error) {
				try attachment.makeReader(
					header: header, maxPlaintextLength: 100_000)
			}
			#expect(throws: error) {
				try attachment.open(blob, maxPlaintextLength: 100_000)
			}
		}
		for header in [header.dropLast(), blob.prefix(headerLength + 1), Data()] {
			#expect(
				throws: SEALError.headerByteCountMismatch(
					expected: headerLength, got: header.count)
			) {
				try attachment.makeReader(
					header: header, maxPlaintextLength: 100_000)
			}
		}
	}

	@Test("A plaintext digest that the sender sealed but the plaintext doesn't have is refused")
	func refusesFalsePlaintextDigest() throws {
		let plaintext = Self.plaintext(100_000)
		let claimed = Self.longHash(Data("something else".utf8))
		let key = SymmetricKey(size: .bits256)
		let sealed = try Self.scheme().seal(
			plaintext, cek: key, globalAssociatedData: claimed)
		let attachment = try #require(
			Attachment(
				sealHeader: sealed.reference,
				ciphertextDigest: Self.longHash(sealed.object),
				plaintextDigest: claimed, plaintextLength: 100_000,
				contentKey: key.withUnsafeBytes { Data($0) }))
		#expect(throws: AttachmentError.wrongPlaintext) {
			try attachment.open(sealed.object, maxPlaintextLength: 100_000)
		}
	}

	@Test("A claimed length over the limit is refused, and one at the limit is not")
	func limitsPlaintextLength() throws {
		func check(
			_ attachment: Attachment, _ blob: Data, limit: Int, isAllowed: Bool,
			sourceLocation: SourceLocation = #_sourceLocation
		) throws {
			let header = blob.prefix(176)
			let calls: [() throws -> Void] = [
				{ _ = try attachment.geometry(maxPlaintextLength: limit) },
				{
					_ = try attachment.makeReader(
						header: header, maxPlaintextLength: limit)
				},
				{ _ = try attachment.open(blob, maxPlaintextLength: limit) },
			]
			for call in calls {
				if isAllowed {
					#expect(throws: Never.self, sourceLocation: sourceLocation)
					{ try call() }
				} else {
					#expect(
						throws: AttachmentError.plaintextTooLong,
						sourceLocation: sourceLocation
					) { try call() }
				}
			}
		}
		let (attachment, blob) = try Attachment.seal(Self.plaintext(1000))
		try check(attachment, blob, limit: 1000, isAllowed: true)
		try check(attachment, blob, limit: .max, isAllowed: true)
		try check(attachment, blob, limit: 999, isAllowed: false)
		for limit in [0, -1, .min] {
			try check(attachment, blob, limit: limit, isAllowed: false)
		}

		let (empty, emptyBlob) = try Attachment.seal(Data())
		for limit in [0, -1, .min] {
			try check(empty, emptyBlob, limit: limit, isAllowed: true)
		}

		let longest = UInt64(Int.max / 2)
		for length in [longest + 1, UInt64(Int.max) + 1, .max] {
			try check(
				try changing(attachment, plaintextLength: length), blob,
				limit: .max,
				isAllowed: false)
		}
		#expect(throws: Never.self) {
			try changing(attachment, plaintextLength: longest)
				.geometry(maxPlaintextLength: .max)
		}
	}

	@Test("Segments opened in order lead to the checkpoints and the plaintext digest")
	func digestsWhileOpening() throws {
		let plaintext = Self.plaintext(200_000)
		let (attachment, blob) = try Attachment.seal(plaintext)
		let reader = try reader(of: blob, for: attachment)
		var digest = AttachmentDigest()
		#expect(digest.bytes == Self.longHash(Data()))
		for index in 0..<reader.geometry.segmentCount {
			digest.update(
				with: try reader.decrypt(
					try segment(index, of: blob, for: attachment),
					ofSegment: index))
			let end = try #require(reader.geometry.plaintextRange(ofSegment: index))
				.upperBound
			let checkpoint = AudioParams.Checkpoint(
				segment: index, prefixDigest: Self.longHash(plaintext.prefix(end)))
			#expect(digest.bytes == checkpoint.prefixDigest)
		}
		#expect(digest.bytes == attachment.plaintextDigest)
	}
}
