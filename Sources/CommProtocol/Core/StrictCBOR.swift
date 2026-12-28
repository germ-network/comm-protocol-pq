import Foundation
import SwiftCbor

/// CBOR under the Core Deterministic Encoding Requirements of RFC 8949 section 4.2.1.
///
/// Wire integers are `UInt64`: swift-cbor traps on or truncates a value that overflows a
/// narrower type.
enum StrictCBOR {
	/// Returns the deterministic encoding of `value`.
	static func encode(_ value: some Encodable) throws -> Data {
		try CborEncoder(options: .deterministicCbor).encode(value)
	}

	/// Decodes one deterministically encoded item that fills `data`.
	///
	/// Unknown map keys are ignored. The wire type's `init(from:)` has to read maps, arrays and
	/// byte strings through the `Decoder` methods below, which reject what swift-cbor
	/// would convert. An optional field still reads `null` and `undefined` as absent.
	static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
		let decoder = CborDecoder(
			options: [.deterministicCbor, .singleTopLevelItem, .validUTF8Only])
		decoder.userInfo[isStrictKey] = true
		return try decoder.decode(type, from: data)
	}

	/// Decodes an object that may hold nothing `T` does not model, by requiring that the
	/// decoded value encodes back to `data`.
	static func decodeCanonical<T: Codable>(_ type: T.Type, from data: Data) throws -> T {
		let value = try decode(type, from: data)
		guard try encode(value) == data else {
			throw DecodingError.dataCorrupted(
				.init(codingPath: [], debugDescription: "Not a canonical \(type)."))
		}
		return value
	}

	fileprivate static let isStrictKey = CodingUserInfoKey(rawValue: "StrictCBOR")!

	/// Keeps apart the integer and text keys that a wire type's own keys would conflate.
	fileprivate struct AnyKey: CodingKey {
		let stringValue: String
		let intValue: Int?

		init(stringValue: String) {
			self.stringValue = stringValue
			intValue = nil
		}

		init(intValue: Int) {
			stringValue = String(intValue)
			self.intValue = intValue
		}
	}

	/// Any item, of which only the presence matters.
	fileprivate struct Ignored: Decodable {
		init(from decoder: any Decoder) {}
	}
}

/// Wire types are also stored by the application, in a coder of its choice, so these checks
/// apply only under `StrictCBOR.decode`.
extension Decoder {
	/// Returns the map's container, rejecting a map with a key that is not an integer.
	///
	/// swift-cbor would read the text key `"host"` as the integer key of a case named `host`.
	/// It rejects a map with any key, known or not, that does not fit an `Int`.
	func integerKeyedContainer<Key: CodingKey>(
		keyedBy type: Key.Type
	) throws -> KeyedDecodingContainer<Key> {
		if isStrictCBOR {
			let keys = try container(keyedBy: StrictCBOR.AnyKey.self).allKeys
			guard keys.allSatisfy({ $0.intValue != nil }) else {
				throw corrupted("Expected only integer keys.")
			}
		}
		return try container(keyedBy: type)
	}

	/// Returns the container of an array of exactly `count` items.
	///
	/// swift-cbor would read a map as the array of its keys and values.
	func arrayContainer(count: Int) throws -> any UnkeyedDecodingContainer {
		if isStrictCBOR {
			let items = try singleValueContainer().decode([StrictCBOR.Ignored].self)
			guard items.count == count else {
				throw corrupted("Expected \(count) items, not \(items.count).")
			}
		}
		return try unkeyedContainer()
	}

	/// Returns a byte string, as `Data` that starts at index 0.
	///
	/// swift-cbor would accept a text string, and returns a slice of the input.
	func byteString() throws -> Data {
		let container = try singleValueContainer()
		if isStrictCBOR, (try? container.decode(String.self)) != nil {
			throw corrupted("Expected a byte string, not text.")
		}
		return Data(try container.decode(Data.self))
	}

	private var isStrictCBOR: Bool {
		userInfo[StrictCBOR.isStrictKey] != nil
	}

	private func corrupted(_ description: String) -> DecodingError {
		.dataCorrupted(.init(codingPath: codingPath, debugDescription: description))
	}
}
