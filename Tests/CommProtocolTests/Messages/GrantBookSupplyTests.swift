import Foundation
import Testing

@testable import CommProtocol

struct GrantBookSupplyTests {
	private let standingGrant = MailboxKey(number: 200)

	/// The book of member 0 of 2, the emptied pool it was supplied from, and the 8 grants it
	/// gave member 1.
	private func suppliedPair() -> (GrantBook, GrantPool, [Grant]) {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...8))
		var book = GrantBook(ownIndex: 0, memberCount: 2, standingGrant: standingGrant)
		let given = book.topUp(from: &pool, now: midnight)[1]?.grants ?? []
		return (book, pool, given)
	}

	/// Delivers from member 1 to each of `grants`.
	private func spend(_ grants: ArraySlice<Grant>, in book: inout GrantBook) {
		for grant in grants {
			book.recordDelivery(to: grant.key, from: 1)
		}
	}

	private func stored<T: Codable>(_ value: T) throws -> T {
		try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
	}

	@Test("A founder's introduction gives every other member a full supply, sharing no grant")
	func introductionSuppliesEveryMember() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...20))
		var book = GrantBook(ownIndex: 1, memberCount: 3, standingGrant: standingGrant)

		let supplies = book.topUp(from: &pool, now: midnight)
		#expect(supplies.mapValues(\.grants.count) == [0: 8, 2: 8])
		#expect(Set(supplies.values.flatMap(\.grants)).count == 16)
		#expect(book.topUp(from: &pool, now: midnight) == [:])
	}

	@Test("A member is topped up to the target once its supply is below half")
	func topsUpBelowHalf() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...40))
		var book = GrantBook(ownIndex: 0, memberCount: 3, standingGrant: standingGrant)
		let given = try #require(book.topUp(from: &pool, now: midnight)[1]).grants

		spend(given.prefix(4), in: &book)
		#expect(book.topUp(from: &pool, now: midnight) == [:])
		spend(given[4...4], in: &book)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 5])
		#expect(book.topUp(from: &pool, now: midnight) == [:])

		let larger = book.topUp(from: &pool, now: midnight, target: 17)
		#expect(larger.mapValues(\.grants.count) == [1: 9, 2: 9])

		// Spent by a member it was not given to.
		for grant in larger[1]?.grants ?? [] {
			book.recordDelivery(to: grant.key, from: 2)
		}
		pool.add(grants(101...120))
		#expect(
			book.topUp(from: &pool, now: midnight, target: 17).mapValues(\.grants.count)
				== [1: 9])
	}

	@Test("A grant past half its lifetime stops counting, so an idle member is topped up")
	func agedGrantsStopCounting() throws {
		var (book, pool, _) = suppliedPair()
		pool.add(grants(101...110, mintedAt: midnight + 14 * day))
		#expect(book.topUp(from: &pool, now: midnight + 14.5 * day - 1) == [:])
		let supplies = book.topUp(from: &pool, now: midnight + 14.5 * day)
		#expect(supplies.mapValues(\.grants.count) == [1: 8])
	}

	@Test("A delivery through the standing grant means the sender's supply is exhausted")
	func standingGrantDeliveryMeansExhausted() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...40))
		var book = GrantBook(ownIndex: 0, memberCount: 3, standingGrant: standingGrant)
		_ = book.topUp(from: &pool, now: midnight)

		book.recordDelivery(to: standingGrant, from: 2)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [2: 8])
	}

	@Test("A pool that runs out tops up as far as it goes, and the rest later")
	func shortPoolTopsUpPartially() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...3))
		var book = GrantBook(ownIndex: 0, memberCount: 2, standingGrant: standingGrant)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 3])
		#expect(book.topUp(from: &pool, now: midnight) == [:])
		pool.add(grants(4...20))
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 5])
	}

	@Test(
		"After a relay change a top-up is the whole target, since the holder discards the old grants"
	)
	func topUpAfterRelayChangeIsWhole() throws {
		var (book, pool, given) = suppliedPair()
		spend(given.prefix(5), in: &book)
		pool.changeRelay(to: "b")
		pool.add(grants(101...120, host: "b"))

		let supply = try #require(book.topUp(from: &pool, now: midnight)[1])
		#expect(supply.grants.map(\.host) == Array(repeating: "b", count: 8))

		// The 3 left for the old relay no longer count.
		spend(supply.grants.prefix(5), in: &book)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 5])
	}

	@Test("A member that starts a new lineage is given a full supply again")
	func newLineageIsSuppliedAgain() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...40))
		var book = GrantBook(ownIndex: 0, memberCount: 3, standingGrant: standingGrant)
		_ = book.topUp(from: &pool, now: midnight)

		book.restartStream(of: 1)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 8])
	}

	@Test("An index outside the cohort, or this member's own, changes nothing")
	func foreignIndexesChangeNothing() throws {
		var (book, pool, given) = suppliedPair()
		pool.add(grants(101...120))
		for index: UInt64 in [0, 2] {
			for grant in given {
				book.recordDelivery(to: grant.key, from: index)
			}
			book.recordDelivery(to: standingGrant, from: index)
			book.restartStream(of: index)
			#expect(book.topUp(from: &pool, now: midnight) == [:])
		}
	}

	@Test("A stored book reads back and goes on as before")
	func bookSurvivesStorage() throws {
		var (book, pool, given) = suppliedPair()
		pool.add(grants(101...120))
		spend(given.prefix(4), in: &book)
		book.replaceStandingGrant(with: MailboxKey(number: 201), now: midnight)

		book = try stored(book)
		pool = try stored(pool)
		#expect(book.standingGrant == MailboxKey(number: 201))
		#expect(book.topUp(from: &pool, now: midnight) == [:])
		spend(given[4...4], in: &book)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 5])
		book.recordDelivery(to: standingGrant, from: 1)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 8])
	}

	@Test(
		"A delivery to a replaced standing grant also means the sender's supply is exhausted"
	)
	func replacedStandingGrantDeliveryMeansExhausted() throws {
		var (book, pool, _) = suppliedPair()
		pool.add(grants(101...120))
		book.replaceStandingGrant(with: MailboxKey(number: 201), now: midnight)
		#expect(book.topUp(from: &pool, now: midnight) == [:])

		book.recordDelivery(to: standingGrant, from: 1)
		#expect(book.topUp(from: &pool, now: midnight).mapValues(\.grants.count) == [1: 8])
	}

	@Test(
		"A relay change alone tops up nobody whose supply is at least half"
	)
	func relayChangeAloneTopsUpNobody() throws {
		var (book, pool, given) = suppliedPair()
		spend(given.prefix(4), in: &book)
		pool.changeRelay(to: "b")
		pool.add(grants(101...120, host: "b"))
		#expect(book.topUp(from: &pool, now: midnight) == [:])
	}

	@Test(
		"A top-up that an empty pool cannot serve leaves the grants for the old relay counted"
	)
	func emptyPoolAfterRelayChangeDropsNothing() throws {
		var (book, pool, given) = suppliedPair()
		spend(given.prefix(5), in: &book)
		pool.changeRelay(to: "b")
		#expect(book.topUp(from: &pool, now: midnight) == [:])

		// The 3 left are half of a target of 6, so they still count.
		pool.add(grants(101...120, host: "b"))
		#expect(book.topUp(from: &pool, now: midnight, target: 6) == [:])
	}

	@Test("With a minimum, a member with a full supply is given that many more")
	func givesMinimum() throws {
		var (book, pool, given) = suppliedPair()
		pool.add(grants(101...120))
		let more = try #require(book.topUp(from: &pool, now: midnight, minimum: 2)[1])
		#expect(more.grants.count == 2)
		#expect(book.topUp(from: &pool, now: midnight) == [:])

		// Those given count as supply, beside the ones given before.
		spend(given[...], in: &book)
		spend(more.grants[...], in: &book)
		let refill = try #require(book.topUp(from: &pool, now: midnight, minimum: 2)[1])
		#expect(refill.grants.count == 8)

		var empty = GrantPool(relay: "a")
		#expect(book.topUp(from: &empty, now: midnight, minimum: 1) == [:])
	}

	@Test("A key given is known until its delivery can't be at the relay any more")
	func knowsGivenKeys() throws {
		var (book, pool, given) = suppliedPair()
		pool.add(grants(101...120, mintedAt: midnight + 40 * day))
		#expect(book.ownMailboxKeys == Set(given.map(\.key) + [standingGrant]))

		// Spent, or no longer counted, a grant may still have a delivery waiting.
		spend(given.prefix(4), in: &book)
		let later = try #require(book.topUp(from: &pool, now: midnight + 40 * day)[1])
			.grants
		let keys = Set((given + later).map(\.key) + [standingGrant])
		#expect(book.ownMailboxKeys == keys)
		let expiry = Date(timeIntervalSince1970: TimeInterval(given[0].expiry))
		book.forgetExpiredGrants(now: expiry + 90 * day - 1)
		#expect(book.ownMailboxKeys == keys)
		book.forgetExpiredGrants(now: expiry + 90 * day)
		#expect(book.ownMailboxKeys == Set(later.map(\.key) + [standingGrant]))

		let replacement = MailboxKey(number: 201)
		book.replaceStandingGrant(with: replacement, now: midnight)
		#expect(
			book.ownMailboxKeys == Set(later.map(\.key) + [standingGrant, replacement]))
		book.forgetReplacedStandingGrant(standingGrant)
		#expect(book.ownMailboxKeys == Set(later.map(\.key) + [replacement]))
	}
}
