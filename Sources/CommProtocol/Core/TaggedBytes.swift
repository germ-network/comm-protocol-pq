import Foundation

/// The wire form of a value whose meaning a registered number gives: `[uint .size 2, bstr]`.
///
/// It reads text as bytes, which `StrictCBOR.decodeCanonical` catches and `decode` would not.
struct TaggedBytes: Codable {
	let tag: UInt16
	let bytes: Data

	init(tag: UInt16, bytes: Data) {
		self.tag = tag
		self.bytes = bytes
	}

	init(from decoder: any Decoder) throws {
		var container = try decoder.arrayContainer(count: 2)
		let number = try container.decode(UInt64.self)
		guard let tag = UInt16(exactly: number) else {
			throw DecodingError.dataCorruptedError(
				in: container, debugDescription: "\(number) does not fit 16 bits.")
		}
		self.tag = tag
		// swift-cbor returns a slice of the input.
		bytes = Data(try container.decode(Data.self))
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.unkeyedContainer()
		try container.encode(tag)
		try container.encode(bytes)
	}
}
