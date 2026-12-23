import Foundation
import Testing

@testable import CommProtocol

struct SlotBookTests {
	// MARK: Order of writes

	@Test(
		"A later view, then a higher number, then the greater reference makes the later write"
	)
	func ordersWrites() throws {
		Issue.record("unimplemented")
	}

	@Test("The sender's clock plays no part in the order")
	func ignoresSentAt() throws {
		Issue.record("unimplemented")
	}

	/// Across a change of lineage and two reopened views, with old sessions' frames coming late,
	/// two writes with one number, and frames that come twice.
	@Test("Every order of delivery ends in the same messages and reactions")
	func convergesUnderAnyDeliveryOrder() throws {
		Issue.record("unimplemented")
	}

	// MARK: Messages

	@Test("Writes join one message by what they replace, whichever comes first")
	func joinsInstances() throws {
		Issue.record("unimplemented")
	}

	@Test("Two groups of writes become one message when the write that links them arrives")
	func joinsGroupsLate() throws {
		Issue.record("unimplemented")
	}

	@Test("The oldest instance is the end of the chain of replaced writes, held or not")
	func findsTheOldestInstance() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A write that replaces another member's message makes one of its own and leaves that alone"
	)
	func keepsAuthorsApart() throws {
		Issue.record("unimplemented")
	}

	@Test("An author still edits a message after starting a new lineage")
	func editsAcrossLineages() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Only a message held with two different contents is edited, so a repair is not an edit"
	)
	func tellsEditsFromRepairs() throws {
		Issue.record("unimplemented")
	}

	@Test("A write that can't be rendered still replaces what came before")
	func appliesUnrenderableWrites() throws {
		Issue.record("unimplemented")
	}

	@Test("A reference names nothing until its write is held, whoever replaces it")
	func leavesMissingWritesUnnamed() throws {
		Issue.record("unimplemented")
	}

	// MARK: Reactions

	@Test("Each member has one reaction to a message, whichever instances it reacted to")
	func keepsOneReactionPerMember() throws {
		Issue.record("unimplemented")
	}

	@Test("An empty reaction removes the one before, and a later one sets it again")
	func removesReactions() throws {
		Issue.record("unimplemented")
	}

	@Test("A reaction can come before the message it is to")
	func keepsEarlyReactions() throws {
		Issue.record("unimplemented")
	}

	@Test("A reaction without `inReplyTo` changes nothing")
	func ignoresReactionsToNothing() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Replacing another member's message, held or not, doesn't draw or remove its reactions"
	)
	func keepsReactionsWithTheirMessage() throws {
		Issue.record("unimplemented")
	}

	@Test("A stored book goes on where it was")
	func survivesStorage() throws {
		Issue.record("unimplemented")
	}
}
