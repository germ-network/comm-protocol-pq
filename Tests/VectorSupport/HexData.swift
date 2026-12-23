import Foundation

/// Bytes that a JSON vector file writes as a hex string. Encodes as lowercase.
public struct HexData: Codable, Sendable {
	public let bytes: Data

	public init(_ bytes: Data) {
		self.bytes = bytes
	}

	public init(from decoder: any Decoder) throws {
		let container = try decoder.singleValueContainer()
		let hex = try container.decode(String.self)
		let nibbles = hex.utf8.compactMap(Self.nibble)
		guard nibbles.count == hex.utf8.count, nibbles.count.isMultiple(of: 2) else {
			throw DecodingError.dataCorruptedError(
				in: container, debugDescription: "not whole hex bytes: \(hex)")
		}
		bytes = Data(
			stride(from: 0, to: nibbles.count, by: 2).map {
				nibbles[$0] << 4 | nibbles[$0 + 1]
			})
	}

	public func encode(to encoder: any Encoder) throws {
		let digits = Array("0123456789abcdef")
		var container = encoder.singleValueContainer()
		try container.encode(
			String(bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0x0f)]] }))
	}

	// `UInt8(_:radix:)` would accept a sign, reading "+f" as 15.
	private static func nibble(_ character: UInt8) -> UInt8? {
		switch character {
		case UInt8(ascii: "0")...UInt8(ascii: "9"): character - UInt8(ascii: "0")
		case UInt8(ascii: "a")...UInt8(ascii: "f"): character - UInt8(ascii: "a") + 10
		case UInt8(ascii: "A")...UInt8(ascii: "F"): character - UInt8(ascii: "A") + 10
		default: nil
		}
	}
}
