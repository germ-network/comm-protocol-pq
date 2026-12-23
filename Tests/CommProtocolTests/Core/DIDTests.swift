import Foundation
import Testing

@testable import CommProtocol

struct DIDTests {
	private let precomposed = "did:web:caf\u{e9}"
	private let decomposed = "did:web:cafe\u{301}"

	@Test("DIDs that differ in bytes differ, even in case or Unicode normalization alone")
	func equalityIsBytewise() throws {
		#expect(precomposed == decomposed)
		let dids = try [precomposed, decomposed, "did:web:a", "did:web:A"].map {
			try #require(DID($0))
		}
		#expect(dids[0] != dids[1])
		#expect(dids[2] != dids[3])
		#expect(Set(dids).count == 4)
		#expect(DID(precomposed) == dids[0])
	}

	@Test("DIDs sort by their UTF-8 bytes, not as text")
	func orderIsBytewise() throws {
		let other = "did:web:caff"
		#expect(other < decomposed)
		let (first, second) = try (#require(DID(decomposed)), #require(DID(other)))
		#expect(first < second)
		#expect(!(second < first))
		#expect([second, first].sorted() == [first, second])
	}

	@Test("A DID keeps its bytes when encoded and decoded")
	func codingKeepsBytes() throws {
		for text in [precomposed, decomposed] {
			let did = try #require(DID(text))
			#expect(did.utf8 == Data(text.utf8))
			#expect(Array(did.description.utf8) == Array(text.utf8))

			let encoded = try StrictCBOR.encode(did)
			#expect(encoded == CBORItem.text(text).encoding)
			#expect(try StrictCBOR.decodeCanonical(DID.self, from: encoded) == did)

			let stored = try JSONEncoder().encode([did])
			#expect(try JSONDecoder().decode([DID].self, from: stored) == [did])
		}
	}

	@Test("An empty DID, or one that is not UTF-8, is refused")
	func refusesWhatIsNotText() throws {
		#expect(DID("") == nil)
		#expect(DID(utf8: Data()) == nil)
		#expect(DID(utf8: Data("did:web:".utf8) + [0xff]) == nil)
		#expect(throws: DecodingError.self) {
			try StrictCBOR.decode(DID.self, from: CBORItem.text("").encoding)
		}

		let did = try #require(DID(utf8: Data(decomposed.utf8).asSlice))
		#expect(did == DID(decomposed))
		#expect(did.utf8.startIndex == 0)
	}
}
