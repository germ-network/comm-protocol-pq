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
		fatalError("unimplemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
