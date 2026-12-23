import Foundation

/// A DID as its DID document's `id` gives it, compared, sorted and hashed bytewise.
///
/// `String` would treat canonically equivalent strings as equal.
public struct DID: Hashable, Sendable {
	/// The DID's UTF-8 encoding.
	let utf8: Data

	/// Creates a DID from its UTF-8 encoding, or returns `nil` if `utf8` is empty or is not
	/// UTF-8.
	///
	/// An empty DID would hash the same as an absent one. No other syntax is checked.
	init?(utf8: Data) {
		guard !utf8.isEmpty, String(validating: utf8, as: UTF8.self) != nil else {
			return nil
		}
		// A slice keeps its indices, so copy to start at 0.
		self.utf8 = Data(utf8)
	}
}

extension DID: LosslessStringConvertible {
	/// Creates a DID, or returns `nil` if `description` is empty.
	public init?(_ description: String) {
		self.init(utf8: Data(description.utf8))
	}

	/// The DID as text.
	public var description: String {
		String(decoding: utf8, as: UTF8.self)
	}
}

extension DID: Comparable {
	/// Returns whether `lhs` sorts before `rhs` by the bytes of their UTF-8 encodings.
	public static func < (lhs: DID, rhs: DID) -> Bool {
		lhs.utf8.lexicographicallyPrecedes(rhs.utf8)
	}
}

/// Encodes as a text string.
extension DID: Codable {
	public init(from decoder: any Decoder) throws {
		let container = try decoder.singleValueContainer()
		guard let did = Self(try container.decode(String.self)) else {
			throw DecodingError.dataCorruptedError(
				in: container, debugDescription: "A DID is not empty.")
		}
		self = did
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.singleValueContainer()
		try container.encode(description)
	}
}
