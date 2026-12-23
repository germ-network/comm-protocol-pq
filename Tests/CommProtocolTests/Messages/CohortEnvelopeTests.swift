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

	private func decode(_ encoded: [UInt8]) throws -> CohortEnvelope {
		try StrictCBOR.decode(CohortEnvelope.self, from: Data(encoded))
	}

	// CBOR for a short map, and for byte strings of 24 to 255 zeros.
	private func map(_ entries: [UInt8]...) -> [UInt8] {
		[0xa0 + UInt8(entries.count)] + entries.joined()
	}

	private func zeros(_ count: UInt8) -> [UInt8] {
		[0x58, count] + [UInt8](repeating: 0, count: Int(count))
	}

	private func acks(in vector: Vector) throws -> [UInt64: Ack] {
		try Dictionary(
			uniqueKeysWithValues: vector.acks.map {
				(
					$0.member,
					try #require(Ack(high: $0.high, bitmap: $0.bitmap?.bytes))
				)
			})
	}

	static func supplies(_ grants: [Vector.Given]) throws -> [UInt64: Supply] {
		try Dictionary(
			uniqueKeysWithValues: grants.map { given in
				let grants = try given.grants.map {
					Grant(
						key: try #require(MailboxKey($0.key.bytes)),
						host: $0.host,
						expiry: $0.expiry)
				}
				return (given.member, Supply(grants))
			})
	}

	@Test("Known encodings decode to the fields they were made from")
	func decodesKnownEncodings() throws {
		for vector in try VectorFile.load("cohort-envelope", as: [Vector].self) {
			let frame = try StrictCBOR.decode(
				CohortEnvelope.self, from: vector.encoded.bytes)
			let name = Comment(rawValue: vector.name)
			#expect(frame.seq == vector.seq, name)
			#expect(try frame.acks == acks(in: vector), name)
			#expect(frame.content == vector.content?.bytes, name)
			#expect(frame.thread?.bytes == vector.thread?.bytes, name)
			#expect(try frame.grants == Self.supplies(vector.grants), name)
			#expect(frame.standingGrant?.bytes == vector.standingGrant?.bytes, name)
		}
	}

	@Test("A frame with content encodes as in another implementation")
	func matchesKnownEncodings() throws {
		for vector in try VectorFile.load("cohort-envelope", as: [Vector].self) {
			guard let content = vector.content else { continue }
			let frame = CohortEnvelope(
				seq: vector.seq, content: content.bytes,
				thread: try vector.thread.map { try #require(ThreadID($0.bytes)) },
				acks: try acks(in: vector),
				grants: try Self.supplies(vector.grants),
				standingGrant: try vector.standingGrant.map {
					try #require(MailboxKey($0.bytes))
				})
			#expect(
				try StrictCBOR.encode(frame) == vector.encoded.bytes,
				"\(vector.name)")
		}
	}

	@Test("Unknown keys in a frame or an acknowledgement are ignored")
	func ignoresUnknownKeys() throws {
		// 9: [0] and -5: "x"
		let unknown: [[UInt8]] = [[9, 0x81, 0], [0x24, 0x61, 0x78]]
		let known = try decode(map([1, 7], [2] + map([0] + map([1, 5]))))
		#expect(known.seq == 7)
		#expect(known.acks == [0: Ack(high: 5, bitmap: nil)])
		for entry in unknown {
			#expect(
				try decode(map([1, 7], [2] + map([0] + map([1, 5])), entry))
					== known)
			#expect(
				try decode(map([1, 7], [2] + map([0] + map([1, 5], entry))))
					== known)
		}
	}

	@Test("A frame that breaks one rule of its format is rejected")
	func rejectsMalformedFrames() throws {
		let seq: [UInt8] = [1, 1]
		let ack = map([1, 1])
		// [["a", [[1, [key]]]]]
		let supply: [UInt8] = [0x81, 0x82, 0x61, 0x61, 0x81, 0x82, 1, 0x81] + zeros(32)
		let largest: [UInt8] = [0x1b] + [UInt8](repeating: 0xff, count: 8)

		let wellFormed: [(String, [UInt8])] = [
			("only seq", map(seq)),
			("acks", map(seq, [2] + map([0] + ack))),
			(
				"bitmap of 1 byte",
				map(seq, [2] + map([0] + map([1, 1], [2, 0x41, 0])))
			),
			(
				"bitmap of 128 bytes",
				map(seq, [2] + map([0] + map([1, 1], [2] + zeros(128))))
			),
			("the largest member index", map(seq, [2] + map(largest + ack))),
			("content", map(seq, [3, 0x41, 0x61])),
			("thread", map(seq, [4, 0x50] + [UInt8](repeating: 0, count: 16))),
			("grants", map(seq, [5] + map([0] + supply))),
			("standing grant", map(seq, [6] + zeros(32))),
		]
		for (name, encoded) in wellFormed {
			#expect(throws: Never.self, "\(name)") { try decode(encoded) }
		}
		#expect(
			try decode(map(seq, [2] + map(largest + ack))).acks
				== [.max: Ack(high: 1, bitmap: nil)])
		let frame = CohortEnvelope(
			seq: 1, content: Data([0]),
			acks: [.max: try #require(Ack(high: 1, bitmap: nil))])
		#expect(
			try StrictCBOR.decode(CohortEnvelope.self, from: StrictCBOR.encode(frame))
				== frame)
		// A supply skips what it cannot decode, so decoding alone does not show it well formed.
		#expect(try decode(map(seq, [5] + map([0] + supply))).grants[0]?.grants.count == 1)

		var malformed: [(String, [UInt8])] = [
			("no seq", map([3, 0x41, 0x61])),
			("seq as text", map([1, 0x61, 0x31])),
			("a negative seq", map([1, 0x20])),
			("a negative high", map(seq, [2] + map([0] + map([1, 0x20])))),
			("a text key", map(seq, [0x61, 0x33, 0x41, 0x61])),
			("a negative member index in acks", map(seq, [2] + map([0x20] + ack))),
			("a text member index in acks", map(seq, [2] + map([0x61, 0x30] + ack))),
			("a negative member index in grants", map(seq, [5] + map([0x20] + supply))),
			(
				"a text member index in grants",
				map(seq, [5] + map([0x61, 0x30] + supply))
			),
			("acks as an array", map(seq, [2, 0x82, 0] + ack)),
			("grants as an array", map(seq, [5, 0x82, 0] + supply)),
			("empty acks", map(seq, [2] + map())),
			("empty grants", map(seq, [5] + map())),
			("an empty supply", map(seq, [5] + map([0, 0x80]))),
			("an ack without high", map(seq, [2] + map([0] + map([2, 0x41, 0])))),
			(
				"a text key in an ack",
				map(seq, [2] + map([0] + map([1, 1], [0x61, 0x32, 0])))
			),
			("an empty bitmap", map(seq, [2] + map([0] + map([1, 1], [2, 0x40])))),
			(
				"a bitmap of 129 bytes",
				map(seq, [2] + map([0] + map([1, 1], [2] + zeros(129))))
			),
			(
				"a bitmap as text",
				map(seq, [2] + map([0] + map([1, 1], [2, 0x61, 0x61])))
			),
			(
				"a thread of 15 bytes",
				map(seq, [4, 0x4f] + [UInt8](repeating: 0, count: 15))
			),
			(
				"a thread as text",
				map(seq, [4, 0x70] + [UInt8](repeating: 0x61, count: 16))
			),
			("a standing grant of 31 bytes", map(seq, [6] + zeros(31))),
			("content as text", map(seq, [3, 0x61, 0x61])),
			("unsorted keys", map([3, 0x41, 0x61], seq)),
			("a duplicate key", map(seq, seq)),
			("trailing bytes", map(seq) + [0]),
		]
		for (name, missing): (String, UInt8) in [("null", 0xf6), ("undefined", 0xf7)] {
			for key: UInt8 in 2...6 {
				malformed.append(
					("\(name) for key \(key)", map(seq, [key, missing])))
			}
			malformed.append(
				(
					"\(name) for a bitmap",
					map(seq, [2] + map([0] + map([1, 1], [2, missing])))
				))
		}
		for (name, encoded) in malformed {
			#expect(throws: DecodingError.self, "\(name)") { try decode(encoded) }
		}
	}

	@Test("An acknowledgement's bitmap is 1 to 128 bytes, and a thread id is 16")
	func refusesToMakeWrongLengths() {
		#expect(Ack(high: 1, bitmap: nil) != nil)
		for (count, isValid) in [(0, false), (1, true), (128, true), (129, false)] {
			#expect((Ack(high: 1, bitmap: Data(count: count)) != nil) == isValid)
		}
		for (count, isValid) in [(0, false), (15, false), (16, true), (17, false)] {
			#expect((ThreadID(Data(count: count)) != nil) == isValid)
		}
		// A slice keeps its indices.
		#expect(Ack(high: 1, bitmap: Data(count: 2).dropFirst())?.bitmap?.startIndex == 0)
		#expect(ThreadID(Data(count: 17).dropFirst())?.bytes.startIndex == 0)
	}
}
