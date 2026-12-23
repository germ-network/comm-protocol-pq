import Foundation
import Testing

@testable import CommProtocol

struct GrantBookStandingGrantTests {
	private let first = MailboxKey(number: 201)
	private let second = MailboxKey(number: 202)
	/// The book of member 0 of 3.
	private let book = GrantBook(
		ownIndex: 0, memberCount: 3, standingGrant: MailboxKey(number: 201))

	/// `book` once frame 1 brought both other members its first standing grant.
	private func acknowledgedBook() -> GrantBook {
		var book = book
		_ = book.includeStandingGrant(inFrame: 1)
		confirm(frame: 1, in: &book)
		return book
	}

	private func confirm(frame seq: UInt64, in book: inout GrantBook) {
		book.recordConfirmation(ofFrame: seq, by: 1)
		book.recordConfirmation(ofFrame: seq, by: 2)
	}

	@Test(
		"A member that founded no session sends its first standing grant until every member acknowledges a frame that carried it"
	)
	func nonFounderSendsFirstStandingGrantToEveryMember() throws {
		var book = book
		#expect(book.standingGrant == first)
		#expect(book.includeStandingGrant(inFrame: 1) == first)
		book.recordConfirmation(ofFrame: 1, by: 1)
		#expect(book.includeStandingGrant(inFrame: 2) == first)
		book.recordConfirmation(ofFrame: 2, by: 2)
		#expect(book.includeStandingGrant(inFrame: 3) == nil)
	}

	@Test("A founder stops sending its first standing grant once every member has joined")
	func founderStopsOnceEveryMemberJoined() throws {
		var book = book
		book.recordJoin(by: 1, introducedWith: first)
		#expect(book.includeStandingGrant(inFrame: 1) == first)
		book.recordJoin(by: 2, introducedWith: first)
		#expect(book.includeStandingGrant(inFrame: 2) == nil)
	}

	@Test(
		"A replacement is sent until acknowledged, even if every member joined a session introduced with it"
	)
	func replacementIsSentUntilAcknowledged() throws {
		var book = acknowledgedBook()
		book.replaceStandingGrant(with: second, now: midnight)
		#expect(book.standingGrant == second)
		book.recordJoin(by: 1, introducedWith: second)
		book.recordJoin(by: 2, introducedWith: second)
		#expect(book.includeStandingGrant(inFrame: 2) == second)
		book.recordConfirmation(ofFrame: 2, by: 1)
		#expect(book.includeStandingGrant(inFrame: 3) == second)
		book.recordConfirmation(ofFrame: 2, by: 2)
		#expect(book.includeStandingGrant(inFrame: 4) == nil)
	}

	@Test("An acknowledgement of a frame sent before the replacement does not count")
	func earlierAcknowledgementDoesNotCount() throws {
		var book = book
		_ = book.includeStandingGrant(inFrame: 1)
		_ = book.includeStandingGrant(inFrame: 2)
		book.replaceStandingGrant(with: second, now: midnight)
		// Before and after a frame has carried the replacement.
		confirm(frame: 2, in: &book)
		#expect(book.includeStandingGrant(inFrame: 3) == second)
		confirm(frame: 2, in: &book)
		#expect(book.includeStandingGrant(inFrame: 4) == second)
		confirm(frame: 4, in: &book)
		#expect(book.includeStandingGrant(inFrame: 5) == nil)
	}

	@Test(
		"A replaced standing grant stays registered until every member acknowledges the current one"
	)
	func replacedStaysRegisteredUntilAcknowledged() throws {
		var book = acknowledgedBook()
		#expect(book.registeredStandingGrants == [first])
		book.replaceStandingGrant(with: second, now: midnight)
		#expect(Set(book.registeredStandingGrants) == [first, second])
		#expect(book.standingGrantsToUnregister(now: midnight) == [])

		_ = book.includeStandingGrant(inFrame: 2)
		book.recordConfirmation(ofFrame: 2, by: 1)
		#expect(book.standingGrantsToUnregister(now: midnight) == [])
		book.recordConfirmation(ofFrame: 2, by: 2)
		#expect(book.standingGrantsToUnregister(now: midnight) == [first])
		#expect(Set(book.registeredStandingGrants) == [first, second])

		book.forgetReplacedStandingGrant(second)
		#expect(Set(book.registeredStandingGrants) == [first, second])
		book.forgetReplacedStandingGrant(first)
		#expect(book.registeredStandingGrants == [second])
		#expect(book.standingGrantsToUnregister(now: midnight) == [])
	}

	@Test(
		"A replaced standing grant is unregistered after the absence horizon, acknowledged or not"
	)
	func replacedIsUnregisteredAfterHorizon() throws {
		var book = book
		let third = MailboxKey(number: 203)
		book.replaceStandingGrant(with: second, now: midnight)
		book.replaceStandingGrant(with: third, now: midnight + 10 * day)
		#expect(book.standingGrantsToUnregister(now: midnight + 90 * day - 1) == [])
		#expect(book.standingGrantsToUnregister(now: midnight + 90 * day) == [first])
		#expect(
			book.standingGrantsToUnregister(now: midnight + 100 * day) == [
				first, second,
			])
		#expect(book.includeStandingGrant(inFrame: 1) == third)
	}

	@Test("A member that starts a new lineage is sent the standing grant again")
	func newLineageIsSentStandingGrantAgain() throws {
		var book = acknowledgedBook()
		#expect(book.includeStandingGrant(inFrame: 2) == nil)
		book.restartStream(of: 1)
		#expect(book.includeStandingGrant(inFrame: 3) == first)
		book.recordConfirmation(ofFrame: 2, by: 1)
		#expect(book.includeStandingGrant(inFrame: 4) == first)
		book.recordConfirmation(ofFrame: 3, by: 1)
		#expect(book.includeStandingGrant(inFrame: 5) == nil)

		// The same while the first is still being sent.
		var sending = self.book
		_ = sending.includeStandingGrant(inFrame: 1)
		sending.recordConfirmation(ofFrame: 1, by: 2)
		sending.restartStream(of: 1)
		#expect(sending.includeStandingGrant(inFrame: 2) == first)
		sending.recordConfirmation(ofFrame: 1, by: 1)
		#expect(sending.includeStandingGrant(inFrame: 3) == first)
		sending.recordConfirmation(ofFrame: 2, by: 1)
		#expect(sending.includeStandingGrant(inFrame: 4) == nil)

		var founder = self.book
		#expect(founder.includeStandingGrant(inFrame: 1) == first)
		founder.recordJoin(by: 1, introducedWith: first)
		founder.recordJoin(by: 2, introducedWith: first)
		#expect(founder.includeStandingGrant(inFrame: 2) == nil)
		// Frame 2 carried nothing, so its confirmation counts for nothing.
		founder.recordConfirmation(ofFrame: 2, by: 2)
		founder.restartStream(of: 1)
		#expect(founder.includeStandingGrant(inFrame: 3) == first)
		founder.recordConfirmation(ofFrame: 3, by: 1)
		#expect(founder.includeStandingGrant(inFrame: 4) == first)
	}

	@Test(
		"A first standing grant is still sent when some members joined and the others acknowledged"
	)
	func joinsAndAcknowledgementsDoNotCombine() throws {
		var book = book
		book.recordJoin(by: 1, introducedWith: first)
		_ = book.includeStandingGrant(inFrame: 1)
		book.recordConfirmation(ofFrame: 1, by: 2)
		#expect(book.includeStandingGrant(inFrame: 2) == first)
		book.recordConfirmation(ofFrame: 1, by: 1)
		#expect(book.includeStandingGrant(inFrame: 3) == nil)
	}

	@Test(
		"A join introduced with another standing grant than the current one does not count"
	)
	func joinWithAnotherStandingGrantDoesNotCount() throws {
		var book = book
		book.recordJoin(by: 1, introducedWith: first)
		book.recordJoin(by: 2, introducedWith: second)
		#expect(book.includeStandingGrant(inFrame: 1) == first)
	}

	@Test(
		"A join or confirmation by an index outside the cohort, or this member's own, does not count"
	)
	func foreignIndexesDoNotCount() throws {
		var book = book
		_ = book.includeStandingGrant(inFrame: 1)
		book.recordJoin(by: 1, introducedWith: first)
		book.recordConfirmation(ofFrame: 1, by: 1)
		for index: UInt64 in [0, 3] {
			var joined = book
			joined.recordJoin(by: index, introducedWith: first)
			#expect(joined.includeStandingGrant(inFrame: 2) == first)
			joined.recordConfirmation(ofFrame: 1, by: 2)
			#expect(joined.includeStandingGrant(inFrame: 3) == nil)

			var confirmed = book
			confirmed.recordConfirmation(ofFrame: 1, by: index)
			#expect(confirmed.includeStandingGrant(inFrame: 2) == first)
			confirmed.recordJoin(by: 2, introducedWith: first)
			#expect(confirmed.includeStandingGrant(inFrame: 3) == nil)

			var restarted = book
			restarted.restartStream(of: index)
			restarted.recordConfirmation(ofFrame: 1, by: 2)
			#expect(restarted.includeStandingGrant(inFrame: 2) == nil)
		}
	}

	@Test(
		"A stored book keeps what it holds and where its standing grant stands"
	)
	func standingGrantStateSurvivesStorage() throws {
		var book = acknowledgedBook()
		book.receive(grants: [0: Supply(grants(1...1))], from: 1)
		book.receive(standingGrant: MailboxKey(number: 101), from: 1, inFrame: 5)
		book.replaceStandingGrant(with: second, now: midnight)
		_ = book.includeStandingGrant(inFrame: 2)
		book.recordConfirmation(ofFrame: 2, by: 1)

		book = try JSONDecoder().decode(GrantBook.self, from: JSONEncoder().encode(book))
		book.receive(standingGrant: MailboxKey(number: 102), from: 1, inFrame: 4)
		#expect(book.takeAddress(for: 1, now: midnight) == .grant(grants(1...1)[0]))
		#expect(book.heldStandingGrant(from: 1) == MailboxKey(number: 101))

		// A replacement, so joins do not count, and first carried in frame 2.
		book.recordJoin(by: 1, introducedWith: second)
		book.recordJoin(by: 2, introducedWith: second)
		book.recordConfirmation(ofFrame: 1, by: 2)
		#expect(book.includeStandingGrant(inFrame: 3) == second)
		#expect(book.standingGrantsToUnregister(now: midnight + 90 * day) == [first])
		book.recordConfirmation(ofFrame: 2, by: 2)
		#expect(book.includeStandingGrant(inFrame: 4) == nil)
	}
}
