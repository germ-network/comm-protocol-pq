import Foundation
import SwiftCbor
import Testing

struct CBORIntegerKeyTests {
	private struct Record: Codable, Equatable {
		// Declared out of order, so the encoder has to sort the keys.
		enum CodingKeys: Int, CodingKey {
			case negative = -1
			case positive = 1
		}

		let negative: Int
		let positive: Int
	}

	@Test("Integer coding keys encode as CBOR integer keys, negative ones included")
	func integerCodingKeysEncodeAsIntegers() throws {
		let record = Record(negative: 3, positive: 2)
		// {1: 2, -1: 3}. RFC 8949 section 4.2.1 sorts keys by their encoded bytes: 01, then 20.
		let expected = Data([0xa2, 0x01, 0x02, 0x20, 0x03])

		#expect(try CborEncoder(options: .deterministicCbor).encode(record) == expected)
		#expect(
			try CborDecoder(options: .deterministicCbor).decode(
				Record.self, from: expected)
				== record)
	}
}
