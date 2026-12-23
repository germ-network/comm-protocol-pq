import Foundation
import Testing
import VectorSupport

struct HexDataTests {
	@Test("Either case decodes, and encoding writes lowercase")
	func decodesEitherCaseAndEncodesLowercase() throws {
		let json = Data(#"["00ff1a", "00FF1A", "aBcDeF", ""]"#.utf8)
		let decoded = try JSONDecoder().decode([HexData].self, from: json)
		#expect(
			decoded.map(\.bytes) == [
				Data([0x00, 0xff, 0x1a]), Data([0x00, 0xff, 0x1a]),
				Data([0xab, 0xcd, 0xef]), Data(),
			])

		let encoded = try JSONEncoder().encode(decoded)
		#expect(
			String(decoding: encoded, as: UTF8.self)
				== #"["00ff1a","00ff1a","abcdef",""]"#)
	}

	@Test(
		"A string that is not whole hex bytes is rejected",
		arguments: [
			"0", "abc", "+f", "-0", "0x", " 1", "é",
			// The neighbours of each digit range.
			"0/", "0:", "0@", "0G", "0`", "0g",
		])
	func rejectsNonHex(_ string: String) throws {
		let json = try JSONEncoder().encode([string])
		let error = #expect(throws: DecodingError.self) {
			try JSONDecoder().decode([HexData].self, from: json)
		}
		guard case .dataCorrupted = error else {
			Issue.record("expected dataCorrupted, got \(String(describing: error))")
			return
		}
	}
}
