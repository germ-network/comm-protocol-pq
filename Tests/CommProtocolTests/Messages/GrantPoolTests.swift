import Foundation
import Testing

@testable import CommProtocol

struct GrantPoolTests {
	@Test(
		"The pool reports how many grants to mint, not counting those past half their lifetime"
	)
	func shortfallCountsFreshGrants() throws {
		var pool = GrantPool(relay: "a")
		#expect(pool.shortfall(below: 10, now: midnight) == 10)
		pool.add(grants(1...4))
		#expect(pool.shortfall(below: 10, now: midnight) == 6)
		#expect(pool.shortfall(below: 2, now: midnight) == 0)

		pool.add(grants(5...7, mintedAt: midnight + 10 * day))
		#expect(pool.shortfall(below: 10, now: midnight + 14.5 * day - 1) == 3)
		#expect(pool.shortfall(below: 10, now: midnight + 14.5 * day) == 7)
	}

	@Test(
		"Grants are drawn soonest-expiring first, each once, and never past half their lifetime"
	)
	func drawsFreshGrantsOnce() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...2, mintedAt: midnight + 5 * day))
		pool.add(grants(3...3))
		pool.add(grants(4...4, mintedAt: midnight + 2 * day))
		var aged = pool

		let now = midnight + 5 * day
		#expect(pool.draw(2, now: now).map(\.key) == [3, 4].map(MailboxKey.init(number:)))
		#expect(
			Set(pool.draw(3, now: now).map(\.key))
				== Set([1, 2].map(MailboxKey.init(number:))))
		#expect(pool.draw(1, now: now) == [])

		#expect(
			aged.draw(1, now: midnight + 14.5 * day).map(\.key) == [
				MailboxKey(number: 4)
			])
	}

	@Test("Each standing grant is taken once")
	func takesEachStandingGrantOnce() throws {
		var pool = GrantPool(relay: "a")
		pool.add(standingGrants: [MailboxKey(number: 1)])
		pool.add(standingGrants: [MailboxKey(number: 2)])
		let taken = [pool.takeStandingGrant(), pool.takeStandingGrant()]
		#expect(Set(taken) == [MailboxKey(number: 1), MailboxKey(number: 2)])
		#expect(pool.takeStandingGrant() == nil)
	}

	@Test("After a relay change only grants minted at the new relay are handed out")
	func relayChangeStopsHandingOutOldGrants() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...4))
		pool.add(standingGrants: [MailboxKey(number: 9)])
		pool.changeRelay(to: "a")
		#expect(pool.shortfall(below: 4, now: midnight) == 0)

		pool.changeRelay(to: "b")
		#expect(pool.relay == "b")
		#expect(pool.shortfall(below: 4, now: midnight) == 4)
		pool.add(grants(5...6, host: "b"))
		#expect(Set(pool.draw(4, now: midnight)) == Set(grants(5...6, host: "b")))
		#expect(pool.standingGrants == [MailboxKey(number: 9)])
	}

	@Test("A former relay has to accept until the last grant minted there expires")
	func formerRelayAcceptsUntilLastExpiry() throws {
		var pool = GrantPool(relay: "a")
		pool.add(grants(1...1, mintedAt: midnight + 5 * day))
		pool.add(grants(2...2))
		#expect(pool.draw(2, now: midnight).count == 2)
		#expect(pool.formerRelays == [:])

		pool.changeRelay(to: "b")
		pool.add(grants(3...3, host: "b"))
		#expect(pool.formerRelays == ["a": midnight + 35 * day])
		pool.changeRelay(to: "a")
		pool.changeRelay(to: "b")
		#expect(pool.formerRelays == ["a": midnight + 35 * day])

		pool.forgetFormerRelay("a")
		pool.forgetFormerRelay("b")
		#expect(pool.formerRelays == [:])
		pool.changeRelay(to: "c")
		#expect(pool.formerRelays == ["b": midnight + 30 * day])

		// Standing grants may have been used at a relay where nothing was minted.
		pool.changeRelay(to: "d")
		#expect(pool.formerRelays["c"] == Date(timeIntervalSince1970: 0))
		var unused = GrantPool(relay: "a")
		unused.changeRelay(to: "b")
		#expect(Array(unused.formerRelays.keys) == ["a"])
	}

	@Test("A batch that arrives after its relay was replaced extends that relay's duty only")
	func lateBatchFromFormerRelay() throws {
		var pool = GrantPool(relay: "a")
		pool.changeRelay(to: "b")
		pool.add(grants(1...2, mintedAt: midnight + 10 * day))
		pool.add(grants(3...4))
		#expect(pool.formerRelays == ["a": midnight + 40 * day])
		#expect(pool.draw(4, now: midnight) == [])
	}
}
