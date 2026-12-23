import Foundation

/// Bytes that a JSON vector file writes as a hex string. Encodes as lowercase.
public struct HexData: Codable, Sendable {
	public let bytes: Data

	public init(_ bytes: Data) {
		self.bytes = bytes
	}

	public init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}

	public func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
