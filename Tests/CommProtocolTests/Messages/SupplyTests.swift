import Foundation
import Testing

@testable import CommProtocol

struct SupplyTests {
	private func grant(_ number: UInt8, _ host: String, _ expiry: UInt64) -> Grant {
		Grant(key: MailboxKey(number: number), host: host, expiry: expiry)
	}

	private func decode(_ encoded: [UInt8]) throws -> [Grant] {
		try StrictCBOR.decode(Supply.self, from: Data(encoded)).grants
	}

	// CBOR for short arrays and texts, and for a key.
	private func array(_ items: [UInt8]...) -> [UInt8] {
		[0x80 + UInt8(items.count)] + items.joined()
	}

	private func text(_ string: String) -> [UInt8] {
		[0x60 + UInt8(string.utf8.count)] + Array(string.utf8)
	}

	private func key(_ number: UInt8) -> [UInt8] {
		[0x58, 0x20] + [UInt8](repeating: number, count: 32)
	}

	@Test("Grants sharing a host and an expiry are grouped so that neither repeats")
	func groupsByHostThenExpiry() throws {
		let supply = Supply([
			grant(1, "a", 1), grant(2, "a", 2), grant(3, "b", 1), grant(4, "a", 1),
		])
		let expected = array(
			array(
				text("a"),
				array(array([1], array(key(1), key(4))), array([2], array(key(2))))),
			array(text("b"), array(array([1], array(key(3))))))
		#expect(try StrictCBOR.encode(supply) == Data(expected))
	}

	@Test("A supply decodes to the grants that were encoded")
	func supplyRoundTrips() throws {
		let supply = Supply([
			grant(1, "a", 1), grant(2, "a", 1), grant(3, "a", 2), grant(4, "b", 1),
		])
		let encoded = try StrictCBOR.encode(supply)
		#expect(try StrictCBOR.decode(Supply.self, from: encoded) == supply)
	}

	@Test("A group that cannot be decoded is skipped and the rest kept")
	func skipsUndecodableGroups() throws {
		let good = array([1], array(key(1)))
		let shortKey = [0x58, 0x1f] + [UInt8](repeating: 9, count: 31)
		let badExpiryGroups = [
			array(text("x"), array(key(9))),
			array([2], array(key(9), shortKey)),
			array([2], array()),
			array([2], array(key(9)), [0]),
			// {2: [key]}
			[0xa1, 2] + array(key(9)),
			[0],
		]
		for bad in badExpiryGroups {
			#expect(
				try decode(array(array(text("a"), array(bad, good)))) == [
					grant(1, "a", 1)
				])
		}

		let badHostGroups = [
			array([0], array(good)),
			array(text("b"), array()),
			array(text("b"), array(good), [0]),
			array(text("b")),
			[0xa1] + text("b") + array(good),
			[0],
		]
		for bad in badHostGroups {
			#expect(
				try decode(array(bad, array(text("a"), array(good)))) == [
					grant(1, "a", 1)
				])
			#expect(try decode(array(bad)) == [])
		}
	}

	@Test("A supply with no groups neither encodes nor decodes")
	func rejectsEmptySupply() throws {
		#expect(throws: EncodingError.self) { try StrictCBOR.encode(Supply([])) }
		#expect(throws: DecodingError.self) { try decode(array()) }
	}
}
