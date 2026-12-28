import Foundation
import Testing

@testable import CommProtocol

struct GrantTests {
	private let grant = Grant(
		key: MailboxKey(number: 1), host: "relay", expiry: 1_728_000_000)
	private let keyField = [0x01, 0x58, 0x20] + [UInt8](repeating: 1, count: 32)
	private let hostField = [0x02, 0x65] + Array("relay".utf8)
	private let expiryField: [UInt8] = [0x03, 0x1a, 0x66, 0xff, 0x30, 0x00]

	@Test("A grant encodes as an integer-keyed map, and decodes back")
	func grantRoundTrips() throws {
		let encoded = try StrictCBOR.encode(grant)
		#expect(encoded == Data([0xa3] + keyField + hostField + expiryField))
		#expect(try StrictCBOR.decode(Grant.self, from: encoded) == grant)
	}

	@Test(
		"A grant with an unknown key decodes, and one missing a field or with a short key does not"
	)
	func grantDecodingIsOpenButComplete() throws {
		func decode(_ encoded: [UInt8]) throws -> Grant {
			try StrictCBOR.decode(Grant.self, from: Data(encoded))
		}
		#expect(
			try decode([0xa4] + keyField + hostField + expiryField + [0x04, 0x00])
				== grant)

		#expect(throws: DecodingError.self) { try decode([0xa2] + hostField + expiryField) }
		#expect(throws: DecodingError.self) { try decode([0xa2] + keyField + expiryField) }
		#expect(throws: DecodingError.self) { try decode([0xa2] + keyField + hostField) }
		let shortKey = [0x01, 0x58, 0x1f] + [UInt8](repeating: 1, count: 31)
		#expect(throws: DecodingError.self) {
			try decode([0xa3] + shortKey + hostField + expiryField)
		}
	}

	@Test(
		"A grant expires at the first 00:00 UTC at least 30 days after minting",
		arguments: [
			// 2026-12-02 00:00:00, 2027-01-01
			(1_796_169_600, 1_798_761_600),
			// 2026-12-02 00:00:01, 2027-01-02
			(1_796_169_601, 1_798_848_000),
			// 2026-12-31 23:59:59, 2027-01-31
			(1_798_761_599, 1_801_353_600),
			// 2027-01-30 12:00:00, 2027-03-02
			(1_801_310_400, 1_803_945_600),
			// 2028-01-30 12:00:00, 2028-03-01, across a leap day
			(1_832_846_400, 1_835_481_600),
		] as [(TimeInterval, UInt64)])
	func expiryIsMidnightAtLeastThirtyDaysOn(minted: TimeInterval, expiry: UInt64) throws {
		#expect(Grant.expiry(mintedAt: Date(timeIntervalSince1970: minted)) == expiry)
	}

	@Test("A delivery may not start within a day of expiry")
	func unusableInItsLastDay() throws {
		let expiry = Date(timeIntervalSince1970: TimeInterval(grant.expiry))
		#expect(grant.isUsable(at: expiry - day - 1))
		#expect(!grant.isUsable(at: expiry - day))
		#expect(!grant.isUsable(at: expiry + 1))
	}

	@Test("A grant counts toward supply while more than half its lifetime remains")
	func countsForHalfItsLifetime() throws {
		// The longest lifetime, 31 days less a second.
		let minted = midnight + 1
		let grant = Grant(
			key: MailboxKey(number: 1), host: "a",
			expiry: Grant.expiry(mintedAt: minted))
		#expect(grant.countsTowardSupply(at: minted))
		#expect(grant.countsTowardSupply(at: midnight + 15.5 * day - 1))
		#expect(!grant.countsTowardSupply(at: midnight + 15.5 * day))
	}

	@Test(
		"Grants and supplies stored as JSON read back"
	)
	func grantsSurviveJSON() throws {
		let stored = try JSONEncoder().encode(grant)
		#expect(try JSONDecoder().decode(Grant.self, from: stored) == grant)

		let supply = Supply([grant])
		let storedSupply = try JSONEncoder().encode(supply)
		#expect(try JSONDecoder().decode(Supply.self, from: storedSupply) == supply)
	}
}
