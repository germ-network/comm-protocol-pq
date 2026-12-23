import Foundation
import SwiftCbor

/// CBOR under the Core Deterministic Encoding Requirements of RFC 8949 section 4.2.1.
///
/// Wire integers are `UInt64`: swift-cbor traps on or truncates a value that overflows a
/// narrower type.
enum StrictCBOR {
	/// Returns the deterministic encoding of `value`.
	static func encode(_ value: some Encodable) throws -> Data {
		fatalError("unimplemented")
	}

	/// Decodes one deterministically encoded item that fills `data`.
	///
	/// Unknown map keys are ignored. The wire type's `init(from:)` has to read maps, arrays and
	/// byte strings through the `Decoder` methods below, which reject what swift-cbor
	/// would convert. An optional field still reads `null` and `undefined` as absent.
	static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
		fatalError("unimplemented")
	}

	/// Decodes an object that may hold nothing `T` does not model, by requiring that the
	/// decoded value encodes back to `data`.
	static func decodeCanonical<T: Codable>(_ type: T.Type, from data: Data) throws -> T {
		fatalError("unimplemented")
	}
}

/// Wire types are also stored by the application, in a coder of its choice, so these checks
/// apply only under `StrictCBOR.decode`.
extension Decoder {
	/// Returns the map's container, rejecting a map with a key that is not an integer.
	///
	/// swift-cbor would read the text key `"host"` as the integer key of a case named `host`.
	func integerKeyedContainer<Key: CodingKey>(
		keyedBy type: Key.Type
	) throws -> KeyedDecodingContainer<Key> {
		fatalError("unimplemented")
	}

	/// Returns the container of an array of exactly `count` items.
	///
	/// swift-cbor would read a map as the array of its keys and values.
	func arrayContainer(count: Int) throws -> any UnkeyedDecodingContainer {
		fatalError("unimplemented")
	}

	/// Returns a byte string, as `Data` that starts at index 0.
	///
	/// swift-cbor would accept a text string, and returns a slice of the input.
	func byteString() throws -> Data {
		fatalError("unimplemented")
	}
}
