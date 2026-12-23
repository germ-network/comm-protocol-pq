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

	private static func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("content", as: [Vector].self)
		#expect(vectors.count == 15)
		#expect(Set(vectors.map(\.type)) == [1, 2, 3, 9])
		#expect(Set(vectors.map(\.disposition)) == [1, 2])
		#expect(vectors.filter(\.isFromLaterVersion).count == 2)
		return vectors
	}

	private func media(of vector: Vector) throws -> Body.Media {
		switch vector.type {
		case 1: return .plainText(try text(vector.content))
		case 2: return .markdown(try text(vector.content))
		case 3:
			let external = try #require(vector.external)
			let attachment = CommProtocol.Attachment(
				sealHeader: external.sealHeader.bytes,
				ciphertextDigest: external.ciphertextDigest.bytes,
				plaintextDigest: external.plaintextDigest.bytes,
				plaintextLength: external.plaintextLength,
				contentKey: external.contentKey.bytes)
			let params = vector.params.map { params in
				AudioParams(
					durationMs: params.durationMs,
					checkpoints: params.checkpoints.map {
						.init(
							segment: $0.segment,
							prefixDigest: $0.prefixDigest.bytes)
					})
			}
			return .audio(try #require(attachment), params)
		default: return .unrenderable(type: vector.type)
		}
	}

	private func text(_ content: HexData?) throws -> String {
		let content = try #require(content)
		return try #require(String(validating: content.bytes, as: UTF8.self))
	}

	private func reference(_ bytes: HexData?) throws -> MessageRef? {
		guard let bytes else { return nil }
		let reference: MessageRef = try #require(MessageRef(bytes.bytes))
		return reference
	}

	private func content(in vector: Vector) throws -> Content {
		let disposition = try #require(Body.Disposition(rawValue: vector.disposition))
		let content = Content(
			salt: vector.salt.bytes, sentAt: vector.sentAt,
			body: Body(try media(of: vector), disposition: disposition),
			inReplyTo: try reference(vector.inReplyTo),
			replaces: try reference(vector.replaces), fallback: vector.fallback)
		return try #require(content)
	}

	private func decode(_ encoded: Data) throws -> Content {
		try StrictCBOR.decode(Content.self, from: encoded)
	}

	// MARK: Hand-written contents

	/// The maps a content is made of.
	private enum Level: CaseIterable {
		case content, body, external, params
	}

	/// Bytes that are also text, so that nothing but its type can fail a text string in their
	/// place.
	private static func ascii(_ count: Int) -> String {
		String(repeating: "k", count: count)
	}

	private static let referenceText = "\u{0}\u{1}" + ascii(32)

	private static func bytes(_ text: String) -> CBORItem {
		.bytes(Data(text.utf8))
	}

	/// Every key the format models, in a body of an unknown type, which may have any of them.
	private static let fields: [Level: [Int: CBORItem]] = [
		.content: [
			1: bytes(ascii(16)), 2: 5, 4: bytes(referenceText), 5: bytes(referenceText),
			6: .text("f"),
		],
		.body: [1: 9, 2: 1, 3: bytes("hi")],
		.external: [
			1: bytes("h"), 2: bytes("c"), 3: bytes("p"), 4: 7, 5: bytes(ascii(32)),
		],
		.params: [1: 3, 2: [[0, bytes("d")]]],
	]

	/// Encodes a content that has `fields`, after `change` was made to the map at one level.
	private func encoded(
		changing level: Level? = nil, _ change: (inout [Int: CBORItem]) -> Void = { _ in }
	) -> Data {
		encoded { fields, current in
			var fields = fields
			if current == level { change(&fields) }
			return .sortedMap(fields)
		}
	}

	/// Encodes a content that has `fields`, with each map made by `makeMap`.
	private func encoded(
		making makeMap: ([Int: CBORItem], Level) -> CBORItem
	) -> Data {
		var body = Self.fields[.body]!
		body[4] = makeMap(Self.fields[.external]!, .external)
		body[5] = makeMap(Self.fields[.params]!, .params)
		var content = Self.fields[.content]!
		content[3] = makeMap(body, .body)
		return makeMap(content, .content).encoding
	}

	/// Encodes a content with `body` and only the keys it needs.
	private func encoded(body: [Int: CBORItem]) -> Data {
		CBORItem.map([(1, .bytes(Data(count: 16))), (2, 5), (3, .sortedMap(body))]).encoding
	}

	/// `map` with one more entry, already encoded, at its end.
	private func appending(_ entry: [UInt8], to map: CBORItem) -> CBORItem {
		var encoding = map.encoding
		encoding[0] += 1
		return .encoded(encoding + entry)
	}

	private let audio: [Int: CBORItem] = [1: 3, 2: 1, 4: .sortedMap(fields[.external]!)]

	// MARK: Tests

	@Test("Known encodings decode to the fields they were made from")
	func decodesKnownEncodings() throws {
		for vector in try Self.vectors() {
			#expect(
				try decode(vector.encoded.bytes) == content(in: vector),
				"\(vector.name)")
		}
	}

	@Test("A content encodes as in another implementation")
	func matchesKnownEncodings() throws {
		for vector in try Self.vectors() where !vector.isFromLaterVersion {
			#expect(
				try StrictCBOR.encode(content(in: vector)) == vector.encoded.bytes,
				"\(vector.name)")
		}
	}

	@Test(
		"A reference covers the cohort, the sender and the exact bytes received, unknown keys too"
	)
	func matchesKnownReferences() throws {
		var references: Set<MessageRef> = []
		for vector in try Self.vectors() {
			let author = try #require(DID(vector.sender))
			let cohort = Cohort(
				Set(try vector.cohort.map { try #require(DID($0)) }))
			// A slice keeps its indices.
			for encoded in [
				vector.encoded.bytes,
				(Data([0]) + vector.encoded.bytes).dropFirst(),
			] {
				let write = try Write(
					encoded, by: author, in: cohort, viewOrdinal: 3, seq: 8)
				#expect(
					write.reference.bytes == vector.reference.bytes,
					"\(vector.name)")
				#expect(write.author == author)
				#expect(try write.content == content(in: vector))
				#expect(write.viewOrdinal == 3)
				#expect(write.seq == 8)
				references.insert(write.reference)
			}
		}
		#expect(references.count == 15)

		let cohort = Cohort([aliceDID, bobDID])
		#expect(throws: DecodingError.self) {
			try Write(
				encoded() + [0], by: aliceDID, in: cohort, viewOrdinal: 0, seq: 1)
		}
	}

	@Test("Unknown keys are ignored at every level")
	func ignoresUnknownKeys() throws {
		// 9: [0] and -5: "x"
		let unknown: [[UInt8]] = [[9, 0x81, 0], [0x24, 0x61, 0x78]]
		for body in [[1: 1, 2: 1, 3: Self.bytes("hi")], audio] {
			#expect(
				try decode(
					encoded(
						body: body.merging([9: [0], -5: .text("x")]) { $1 })
				)
					== decode(encoded(body: body)))
		}
		let known = try decode(encoded())
		for level in Level.allCases {
			for entry in unknown {
				let encoded = encoded {
					$1 == level
						? appending(entry, to: .sortedMap($0))
						: .sortedMap($0)
				}
				#expect(try decode(encoded) == known, "\(level)")
			}
		}
	}

	@Test("A content that breaks one rule of its format is rejected")
	func rejectsMalformedContents() throws {
		let floatingOne = CBORItem.encoded(Data([0xf9, 0x3c, 0x00]))
		let largest = CBORItem.encoded(Data([0x1b] + [UInt8](repeating: 0xff, count: 8)))
		func tagged(_ item: CBORItem) -> CBORItem { .encoded([0xc1] + item.encoding) }
		func text(_ count: Int) -> CBORItem { .text(Self.ascii(count)) }
		func zeros(_ count: Int) -> CBORItem { .bytes(Data(count: count)) }
		func reference(_ number: UInt8, _ count: Int) -> CBORItem {
			.bytes(Data([0, number]) + Data(count: count))
		}
		// Unlike a map, an array of keys and values, or a map in its place, holds what a reader
		// that takes one for the other needs.
		let flatBody: CBORItem = [1, 9, 2, 1]
		let flatParams: CBORItem = [1, 3]
		let mapOfCheckpoints = CBORItem.encoded(
			Data([0xa1])
				+ CBORItem.array([0, .bytes(Data([0xaa]))]).encoding
				+ CBORItem.array([1, .bytes(Data([0xbb]))]).encoding)
		let digest = Self.bytes("d")

		#expect(throws: Never.self) { try decode(encoded()) }
		let wellFormed: [(Level, Int, [CBORItem?])] = [
			(.content, 1, [zeros(16)]),
			(.content, 2, [0, largest]),
			(.content, 4, [nil, reference(1, 32)]),
			(.content, 5, [nil, reference(1, 32)]),
			(.content, 6, [nil, .text("")]),
			(.body, 1, [0, largest]),
			(.body, 2, [0, largest]),
			(.body, 3, [nil, zeros(0)]),
			(.body, 4, [nil]),
			(.body, 5, [nil]),
			(.external, 1, [zeros(0)]),
			(.external, 2, [zeros(0)]),
			(.external, 3, [zeros(0)]),
			(.external, 4, [0, largest]),
			(.external, 5, [zeros(32)]),
			(.params, 1, [0, largest]),
			(.params, 2, [nil, [], [[largest, zeros(0)], [0, digest]]]),
		]
		for (level, key, values) in wellFormed {
			for value in values {
				#expect(throws: Never.self, "\(level) \(key): \(value as Any)") {
					try decode(encoded(changing: level) { $0[key] = value })
				}
			}
		}

		let malformed: [(Level, Int, [CBORItem?])] = [
			(
				.content, 1,
				[
					nil, zeros(0), zeros(15), zeros(17), text(16), 1,
					tagged(zeros(16)),
				]
			),
			(.content, 2, [nil, -1, floatingOne, text(1), zeros(1), tagged(5)]),
			(
				.content, 3,
				[
					nil, 1, flatBody, zeros(1), text(1),
					tagged(.sortedMap(Self.fields[.body]!)),
				]
			),
			(
				.content, 4,
				[
					reference(1, 31), reference(1, 33), reference(2, 32),
					reference(0, 32), zeros(0), .text(Self.referenceText), 1,
					.bytes(Data([1, 1]) + Data(count: 32)),
				]
			),
			(
				.content, 5,
				[
					reference(1, 31), reference(1, 33), reference(2, 32),
					reference(0, 32), zeros(0), .text(Self.referenceText), 1,
				]
			),
			(
				.content, 6,
				[Self.bytes("f"), .bytes(Data([0xff])), 1, tagged(.text("f"))]
			),
			(.body, 1, [nil, -1, floatingOne, text(1), zeros(1)]),
			(.body, 2, [nil, -1, floatingOne, text(1), zeros(1)]),
			(.body, 3, [text(2), 1, []]),
			(.body, 4, [1, zeros(1), text(1), []]),
			(.body, 5, [1, zeros(1), text(1), flatParams]),
			(.external, 1, [nil, text(1), 1]),
			(.external, 2, [nil, text(1), 1]),
			(.external, 3, [nil, text(1), 1]),
			(.external, 4, [nil, -1, floatingOne, text(1), zeros(1)]),
			(.external, 5, [nil, zeros(31), zeros(33), text(32), 1]),
			(.params, 1, [nil, -1, floatingOne, text(1), zeros(1)]),
			(
				.params, 2,
				[
					1, zeros(1), text(1), .map([]), mapOfCheckpoints,
					[0, digest],
					[[0]], [[0, digest, 0]], [[]], [[digest, 0]],
					[[-1, digest]],
					[[0, text(1)]], [[0, .null]], [[.null, digest]],
					[.map([(0, digest)])], [.null], [[0, digest], [0]],
				]
			),
		]
		for (level, key, values) in malformed {
			for value in values + [.null, .undefined] {
				#expect(
					throws: DecodingError.self,
					"\(level) \(key): \(value as Any)"
				) {
					try decode(encoded(changing: level) { $0[key] = value })
				}
			}
		}

		for level in Level.allCases {
			// "z": 0, and a second key 30 after the first
			for entries: [[UInt8]] in [
				[[0x61, 0x7a, 0]], [[0x18, 30, 0], [0x18, 30, 0]],
				[[0x18, 31, 0], [0x18, 30, 0]],
			] {
				let encoded = encoded { fields, current in
					guard current == level else { return .sortedMap(fields) }
					return entries.reduce(.sortedMap(fields)) {
						appending($1, to: $0)
					}
				}
				#expect(throws: DecodingError.self, "\(level) \(entries)") {
					try decode(encoded)
				}
			}
		}
		#expect(throws: DecodingError.self) { try decode(encoded() + [0]) }
		#expect(throws: DecodingError.self) { try decode(encoded().dropLast()) }
	}

	@Test("An audio body needs an attachment and has no content")
	func rejectsWrongAudioBodies() throws {
		let params = CBORItem.sortedMap(Self.fields[.params]!)
		for body in [audio, audio.merging([5: params]) { $1 }] {
			guard case .audio = try decode(encoded(body: body)).body.media else {
				Issue.record("not audio: \(body)")
				continue
			}
			var withoutExternal = body
			withoutExternal[4] = nil
			for wrong in [
				withoutExternal, body.merging([3: Self.bytes("hi")]) { $1 },
				body.merging([3: .bytes(Data())]) { $1 },
				withoutExternal.merging([3: Self.bytes("hi")]) { $1 },
			] {
				#expect(throws: DecodingError.self, "\(wrong)") {
					try decode(encoded(body: wrong))
				}
			}
		}
	}

	@Test("Text that is missing or not UTF-8, and an unknown type, leave the fallback to show")
	func keepsWhatItCannotRender() throws {
		func media(_ type: Int, _ content: Data?) throws -> Body.Media {
			let encoded = encoded(changing: .body) {
				$0[1] = .integer(type)
				$0[3] = content.map { .bytes($0) }
			}
			let decoded = try decode(encoded)
			#expect(decoded.fallback == "f")
			#expect(decoded.inReplyTo != nil)
			// A stored one is read again.
			#expect(
				try StrictCBOR.decode(
					Content.self, from: StrictCBOR.encode(decoded))
					== decoded)
			return decoded.body.media
		}

		let malformed: [[UInt8]] = [
			[0xff], [0x68, 0xc3], [0xc0, 0x80], [0xed, 0xa0, 0x80],
			[0xf4, 0x90, 0x80, 0x80],
		]
		for type in [1, 2] {
			#expect(try media(type, nil) == .unrenderable(type: UInt64(type)))
			for bytes in malformed {
				#expect(
					try media(type, Data(bytes))
						== .unrenderable(type: UInt64(type)), "\(bytes)")
			}
		}
		for type in [0, 4, 9, .max] {
			for content in [nil, Data("hi".utf8), Data([0xff])] {
				#expect(
					try media(type, content)
						== .unrenderable(type: UInt64(type)))
			}
		}

		// Only the type and the disposition of such a body are kept.
		let received = encoded(body: [1: 9, 2: 2, 3: Self.bytes("hi")])
		#expect(
			try StrictCBOR.encode(decode(received)) == encoded(body: [1: 9, 2: 2]))

		// Text is kept as it is, with a byte order mark or a zero.
		for text in ["", "\u{FEFF}hi", "a\u{0}b", "e\u{301}"] {
			guard case .plainText(let plain) = try media(1, Data(text.utf8)),
				case .markdown(let markdown) = try media(2, Data(text.utf8))
			else {
				Issue.record("not text: \(text)")
				continue
			}
			#expect(Data(plain.utf8) == Data(text.utf8))
			#expect(Data(markdown.utf8) == Data(text.utf8))
		}
	}

	@Test("An unknown disposition is a message")
	func rendersUnknownDispositions() throws {
		for (disposition, expected): (Int, Body.Disposition) in [
			(0, .render), (1, .render), (2, .reaction), (3, .render), (258, .render),
			(.max, .render),
		] {
			let body = try decode(
				encoded(body: [
					1: 1, 2: .integer(disposition), 3: Self.bytes("hi"),
				])
			).body
			#expect(body == Body(.plainText("hi"), disposition: expected))
		}
	}

	@Test("Salts, attachment keys and references of a wrong length are refused")
	func refusesToMakeWrongLengths() {
		func content(_ salt: Data) -> Content? {
			Content(salt: salt, sentAt: 0, body: Body(.plainText("hi")))
		}
		func attachment(_ field: Data, key: Data) -> CommProtocol.Attachment? {
			CommProtocol.Attachment(
				sealHeader: field, ciphertextDigest: field, plaintextDigest: field,
				plaintextLength: 0, contentKey: key)
		}
		for (count, isValid) in [(0, false), (15, false), (16, true), (17, false)] {
			#expect((content(Data(count: count)) != nil) == isValid)
		}
		for (count, isValid) in [(0, false), (31, false), (32, true), (33, false)] {
			#expect((attachment(Data(), key: Data(count: count)) != nil) == isValid)
			#expect((MessageRef([0, 1] + Data(count: count)) != nil) == isValid)
		}
		for number: [UInt8] in [[0, 0], [0, 2], [1, 0], [1, 1]] {
			#expect(MessageRef(number + Data(count: 32)) == nil)
		}

		// A slice keeps its indices.
		#expect(content(Data(count: 17).dropFirst())?.salt.startIndex == 0)
		let sliced = attachment(
			Data(count: 2).dropFirst(), key: Data(count: 33).dropFirst())
		let checkpoint = AudioParams.Checkpoint(
			segment: 0, prefixDigest: Data(count: 2).dropFirst())
		#expect(checkpoint.prefixDigest.startIndex == 0)
		#expect(sliced?.sealHeader.startIndex == 0)
		#expect(sliced?.ciphertextDigest.startIndex == 0)
		#expect(sliced?.plaintextDigest.startIndex == 0)
		#expect(sliced?.contentKey.startIndex == 0)
		#expect(
			MessageRef((Data([0, 0, 1]) + Data(count: 32)).dropFirst())?.bytes
				.startIndex
				== 0)
	}
}
