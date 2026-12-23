import Foundation
import Testing

@testable import CommProtocol

struct GrantBookHolderTests {
	/// The book of member 0 of 3.
	private let book = GrantBook(
		ownIndex: 0, memberCount: 3, standingGrant: MailboxKey(number: 200))

	/// Takes every grant held from `member`.
	private func taken(from book: inout GrantBook, for member: UInt64) -> Set<Grant> {
		var taken: Set<Grant> = []
		while case .grant(let grant) = book.takeAddress(for: member, now: midnight),
			taken.insert(grant).inserted
		{}
		return taken
	}

	@Test("A holder uses the soonest-expiring grant first, once each, then the standing grant")
	func holderUsesSoonestExpiringFirst() throws {
		var book = book
		book.receive(introducedStandingGrant: MailboxKey(number: 101), from: 1)
		let latest = grants(1...1, mintedAt: midnight + 5 * day)
		let others = grants(2...2) + grants(3...3, mintedAt: midnight + 2 * day)
		book.receive(grants: [0: Supply(latest + others)], from: 1)

		let expected = (others + latest).map(DeliveryAddress.grant)
		for address in expected {
			#expect(book.takeAddress(for: 1, now: midnight) == address)
		}
		for _ in 1...2 {
			#expect(
				book.takeAddress(for: 1, now: midnight)
					== .standingGrant(MailboxKey(number: 101)))
		}
		#expect(book.takeAddress(for: 2, now: midnight) == nil)
	}

	@Test("A holder passes over a grant in its last day")
	func holderSkipsGrantsInTheirLastDay() throws {
		var book = book
		let supply = grants(1...2) + grants(3...3, mintedAt: midnight + day)
		book.receive(grants: [0: Supply(supply)], from: 1)

		let lastDay = midnight + 29 * day
		#expect(book.takeAddress(for: 1, now: lastDay - 1) == .grant(supply[0]))
		#expect(book.takeAddress(for: 1, now: lastDay) == .grant(supply[2]))
		#expect(book.takeAddress(for: 1, now: lastDay) == nil)
	}

	@Test("Grants for a new host displace those held for another, for that member alone")
	func newHostDisplacesOldGrants() throws {
		var book = book
		book.receive(grants: [0: Supply(grants(1...2))], from: 1)
		book.receive(grants: [0: Supply(grants(3...3))], from: 2)
		// Every group in it was skipped, so it names no host.
		book.receive(grants: [0: Supply([])], from: 1)
		var before = book
		#expect(taken(from: &before, for: 1) == Set(grants(1...2)))

		book.receive(grants: [0: Supply(grants(4...4, host: "b"))], from: 1)
		#expect(taken(from: &book, for: 1) == Set(grants(4...4, host: "b")))
		#expect(taken(from: &book, for: 2) == Set(grants(3...3)))
	}

	@Test("A grant received twice is held once")
	func repeatedGrantIsHeldOnce() throws {
		var book = book
		book.receive(grants: [0: Supply(grants(1...1) + grants(1...1))], from: 1)
		book.receive(grants: [0: Supply(grants(1...2))], from: 1)
		#expect(book.takeAddress(for: 1, now: midnight) != nil)
		#expect(book.takeAddress(for: 1, now: midnight) != nil)
		#expect(book.takeAddress(for: 1, now: midnight) == nil)
	}

	@Test(
		"A holder keeps the standing grant from the latest frame, whatever order they arrive in"
	)
	func holderKeepsLatestStandingGrant() throws {
		var book = book
		// Frame number to the key held after it.
		for (seq, held) in [(5, 105), (3, 105), (7, 107), (6, 107)] as [(UInt64, UInt8)] {
			book.receive(
				standingGrant: MailboxKey(number: 100 + UInt8(seq)), from: 1,
				inFrame: seq)
			#expect(book.heldStandingGrant(from: 1) == MailboxKey(number: held))
		}
		#expect(book.heldStandingGrant(from: 2) == nil)
	}

	@Test("An introduction does not displace a standing grant that came in a frame")
	func introductionDoesNotDisplaceReplacement() throws {
		var book = book
		for number: UInt8 in [101, 102] {
			book.receive(introducedStandingGrant: MailboxKey(number: number), from: 1)
			#expect(book.heldStandingGrant(from: 1) == MailboxKey(number: number))
		}
		book.receive(standingGrant: MailboxKey(number: 103), from: 1, inFrame: 1)
		book.receive(introducedStandingGrant: MailboxKey(number: 101), from: 1)
		#expect(book.heldStandingGrant(from: 1) == MailboxKey(number: 103))
	}

	@Test(
		"A member's new stream leaves nothing held from it, and can bring a standing grant from frame 1"
	)
	func newStreamDropsWhatIsHeld() throws {
		var book = book
		for member: UInt64 in [1, 2] {
			book.receive(
				standingGrant: MailboxKey(number: 101), from: member, inFrame: 9)
			book.receive(grants: [0: Supply(grants(1...2))], from: member)
		}
		book.restartStream(of: 1)
		#expect(book.heldStandingGrant(from: 1) == nil)
		#expect(book.takeAddress(for: 1, now: midnight) == nil)
		#expect(taken(from: &book, for: 2) == Set(grants(1...2)))
		for member: UInt64 in [1, 2] {
			book.receive(
				standingGrant: MailboxKey(number: 102), from: member, inFrame: 1)
		}
		#expect(book.heldStandingGrant(from: 1) == MailboxKey(number: 102))
		#expect(book.heldStandingGrant(from: 2) == MailboxKey(number: 101))
	}

	@Test(
		"A new lineage's Introduction replaces the standing grant held from the old one"
	)
	func newLineageIntroductionReplacesStandingGrant() throws {
		var book = book
		book.receive(standingGrant: MailboxKey(number: 101), from: 1, inFrame: 9)
		book.restartStream(of: 1)
		book.receive(introducedStandingGrant: MailboxKey(number: 102), from: 1)
		#expect(book.heldStandingGrant(from: 1) == MailboxKey(number: 102))
	}

	@Test(
		"Only this member's own entry of the grants received is held"
	)
	func holdsOnlyItsOwnEntry() throws {
		var book = book
		let own = Supply(grants(1...2))
		book.receive(
			grants: [0: own, 1: Supply(grants(3...3)), 2: Supply(grants(4...4))],
			from: 1)
		book.receive(grants: [2: Supply(grants(5...5, host: "b"))], from: 1)
		#expect(taken(from: &book, for: 1) == Set(own.grants))
	}

	@Test(
		"A supply naming two hosts keeps both and displaces any other"
	)
	func supplyNamingTwoHosts() throws {
		var book = book
		let both = grants(2...2, host: "b") + grants(3...3, host: "c")
		book.receive(grants: [0: Supply(grants(1...1))], from: 1)
		book.receive(grants: [0: Supply(both)], from: 1)
		var held = book
		#expect(taken(from: &held, for: 1) == Set(both))

		let more = grants(4...4, host: "c") + grants(5...5, host: "b")
		book.receive(grants: [0: Supply(more)], from: 1)
		held = book
		#expect(taken(from: &held, for: 1) == Set(both + more))

		let last = grants(6...6, host: "b")
		book.receive(grants: [0: Supply(last)], from: 1)
		#expect(taken(from: &book, for: 1) == Set([both[0], more[1]] + last))
	}

	@Test(
		"Nothing is held from, or addressed to, an index outside the cohort or this member's own"
	)
	func foreignIndexesHoldNothing() throws {
		var book = book
		for index: UInt64 in [0, 3] {
			book.receive(grants: [0: Supply(grants(1...1))], from: index)
			book.receive(introducedStandingGrant: MailboxKey(number: 101), from: index)
			book.receive(
				standingGrant: MailboxKey(number: 102), from: index, inFrame: 1)
			#expect(book.takeAddress(for: index, now: midnight) == nil)
			#expect(book.heldStandingGrant(from: index) == nil)
		}
	}
}
