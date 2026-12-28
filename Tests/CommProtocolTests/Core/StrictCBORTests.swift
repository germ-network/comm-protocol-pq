import Foundation
import Testing

@testable import CommProtocol

struct StrictCBORTests {
	private struct Numbers: Codable, Equatable {
		enum CodingKeys: Int, CodingKey {
			case count = 1
			case limit = 2
		}

		let count: UInt64
		let limit: UInt64?

		init(count: UInt64, limit: UInt64? = nil) {
			self.count = count
			self.limit = limit
		}

		init(from decoder: any Decoder) throws {
			let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
			count = try container.decode(UInt64.self, forKey: .count)
			limit = try container.decodeIfPresent(UInt64.self, forKey: .limit)
		}
	}

	private struct Bytes: Codable, Equatable {
		let data: Data

		init(_ data: Data) {
			self.data = data
		}

		init(from decoder: any Decoder) throws {
			data = try decoder.byteString()
		}

		func encode(to encoder: any Encoder) throws {
			var container = encoder.singleValueContainer()
			try container.encode(data)
		}
	}

	private struct Pair: Codable, Equatable {
		let first: UInt64
		let second: UInt64

		init(first: UInt64, second: UInt64) {
			self.first = first
			self.second = second
		}

		init(from decoder: any Decoder) throws {
			var container = try decoder.arrayContainer(count: 2)
			first = try container.decode(UInt64.self)
			second = try container.decode(UInt64.self)
		}

		func encode(to encoder: any Encoder) throws {
			var container = encoder.unkeyedContainer()
			try container.encode(first)
			try container.encode(second)
		}
	}

	private struct Record: Codable, Equatable {
		// Declared out of order, so the encoder has to sort the keys.
		enum CodingKeys: Int, CodingKey {
			case negative = -1
			case pair = 3
			case payload = 2
		}

		let negative: UInt64
		let pair: Pair
		let payload: Bytes

		init(negative: UInt64, pair: Pair, payload: Bytes) {
			self.negative = negative
			self.pair = pair
			self.payload = payload
		}

		init(from decoder: any Decoder) throws {
			let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
			negative = try container.decode(UInt64.self, forKey: .negative)
			pair = try container.decode(Pair.self, forKey: .pair)
			payload = try container.decode(Bytes.self, forKey: .payload)
		}
	}

	private let record = Record(
		negative: 8, pair: Pair(first: 6, second: 7), payload: Bytes(Data([1, 2])))
	/// {2: h'0102', 3: [6, 7], -1: 8}. RFC 8949 section 4.2.1 sorts keys by their encoded
	/// bytes, so -1 (0x20) comes last.
	private let recordEncoding = Data([
		0xa3, 0x02, 0x42, 0x01, 0x02, 0x03, 0x82, 0x06, 0x07, 0x20, 0x08,
	])

	private func decode<T: Decodable>(_ type: T.Type, _ encoded: [UInt8]) throws -> T {
		try StrictCBOR.decode(type, from: Data(encoded))
	}

	@Test("Integer-keyed maps encode in the order of their encoded keys, and decode back")
	func integerKeyedMapsRoundTrip() throws {
		let encoded = try StrictCBOR.encode(record)
		#expect(encoded == recordEncoding)
		#expect(try StrictCBOR.decode(Record.self, from: encoded) == record)
	}

	@Test("Encodings that are not deterministic are rejected")
	func rejectsNonDeterministicEncodings() throws {
		// 5 in two bytes.
		#expect(throws: (any Error).self) { try decode(UInt64.self, [0x18, 0x05]) }
		// An indefinite-length array, then byte string.
		#expect(throws: (any Error).self) {
			try decode(Pair.self, [0x9f, 0x06, 0x07, 0xff])
		}
		#expect(throws: (any Error).self) {
			try decode(Bytes.self, [0x5f, 0x41, 0x01, 0xff])
		}
		// Keys out of order, then repeated.
		#expect(throws: (any Error).self) {
			try decode(Numbers.self, [0xa2, 0x02, 0x06, 0x01, 0x05])
		}
		#expect(throws: (any Error).self) {
			try decode(Numbers.self, [0xa2, 0x01, 0x05, 0x01, 0x05])
		}
	}

	@Test("Input that is not exactly one well-formed item is rejected")
	func rejectsMalformedInput() throws {
		#expect(throws: (any Error).self) { try decode(UInt64.self, []) }
		#expect(throws: (any Error).self) { try decode(UInt64.self, [0x05, 0x05]) }
		#expect(throws: (any Error).self) { try decode(Pair.self, [0x82, 0x06]) }
		// Text that is not UTF-8.
		#expect(throws: (any Error).self) { try decode(String.self, [0x61, 0xff]) }
	}

	@Test("A text key is rejected, even one that spells a field's name")
	func rejectsTextKeys() throws {
		let spelledOut = [0xa1, 0x65] + Array("count".utf8) + [0x05]
		#expect(throws: DecodingError.self) { try decode(Numbers.self, spelledOut) }
		// {1: 5, "x": 0}
		#expect(throws: DecodingError.self) {
			try decode(Numbers.self, [0xa2, 0x01, 0x05, 0x61, 0x78, 0x00])
		}
	}

	@Test("A text string is rejected where bytes are expected")
	func rejectsTextForBytes() throws {
		#expect(try decode(Bytes.self, [0x42, 0x61, 0x62]).data == Data("ab".utf8))
		#expect(throws: DecodingError.self) { try decode(Bytes.self, [0x62, 0x61, 0x62]) }
	}

	@Test("A map, or an array of another length, is rejected where an array is expected")
	func rejectsOtherShapesForArray() throws {
		#expect(try decode(Pair.self, [0x82, 0x06, 0x07]) == Pair(first: 6, second: 7))
		// {6: 7}
		#expect(throws: DecodingError.self) { try decode(Pair.self, [0xa1, 0x06, 0x07]) }
		#expect(throws: DecodingError.self) { try decode(Pair.self, [0x81, 0x06]) }
		#expect(throws: DecodingError.self) {
			try decode(Pair.self, [0x83, 0x06, 0x07, 0x08])
		}
	}

	@Test("An unknown integer key is ignored")
	func ignoresUnknownIntegerKeys() throws {
		// {1: 5, 9: [0], -5: "x"}
		let encoded: [UInt8] = [0xa3, 0x01, 0x05, 0x09, 0x81, 0x00, 0x24, 0x61, 0x78]
		#expect(try decode(Numbers.self, encoded) == Numbers(count: 5))
	}

	@Test("Integers up to 2^64 - 1 survive a round trip")
	func integersRoundTripToTheirMaximum() throws {
		let encoded = try StrictCBOR.encode(UInt64.max)
		#expect(encoded == Data([0x1b] + Array(repeating: 0xff, count: 8)))
		#expect(try StrictCBOR.decode(UInt64.self, from: encoded) == .max)
	}

	@Test("A slice of a larger buffer decodes, and decoded bytes start at index 0")
	func decodesSlices() throws {
		let slice = (Data([0xff, 0xff]) + recordEncoding + [0xff]).dropFirst(2).dropLast()
		#expect(slice.startIndex == 2)
		let decoded = try StrictCBOR.decode(Record.self, from: slice)
		#expect(decoded == record)
		#expect(decoded.payload.data.startIndex == 0)
		#expect(try StrictCBOR.decodeCanonical(Record.self, from: slice) == record)
	}

	@Test("A canonical object is rejected if anything in it is not modelled")
	func canonicalRejectsUnmodelledContent() throws {
		func decodeCanonical(_ encoded: [UInt8]) throws -> Numbers {
			try StrictCBOR.decodeCanonical(Numbers.self, from: Data(encoded))
		}
		#expect(try decodeCanonical([0xa1, 0x01, 0x05]) == Numbers(count: 5))

		// {1: 5, 9: 0} and {1: 5, 2: null}, which `decode` accepts.
		for encoded: [UInt8] in [
			[0xa2, 0x01, 0x05, 0x09, 0x00], [0xa2, 0x01, 0x05, 0x02, 0xf6],
		] {
			#expect(try decode(Numbers.self, encoded) == Numbers(count: 5))
			#expect(throws: DecodingError.self) { try decodeCanonical(encoded) }
		}
	}

	@Test("A wire type stored as JSON reads back")
	func wireTypesSurviveJSON() throws {
		let stored = try JSONEncoder().encode(record)
		#expect(try JSONDecoder().decode(Record.self, from: stored) == record)
	}
}
