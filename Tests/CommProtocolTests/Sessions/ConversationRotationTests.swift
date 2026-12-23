import Foundation
import Testing

@testable import CommProtocol

@Suite("Taking up a new identity key")
struct ConversationRotationTests {
	@Test(
		"After this member's succession its next message presents the new key, the ones after make no further commit, and the conversation goes on both ways"
	)
	func takesUpKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new key waits until this member may commit, and messages go on without it"
	)
	func waitsForTurn() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"An identity key can't be used before this member has read it in its own key record, and messages go on without it"
	)
	func needsPublishedKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A leaf moves over several successions at once"
	)
	func skipsKeys() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Both members can take up new keys in one session"
	)
	func takesUpBothKeys() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A Welcome to a KeyPackage of this member's earlier key can be accepted, and the first message there presents the current one"
	)
	func takesUpKeyAfterAccepting() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"If a commit presents another key than the one to take up, nothing is sent and nothing changes"
	)
	func refusesCommitToOtherKey() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"With a key of another lineage a session is needed, and an earlier key of the lineage changes nothing"
	)
	func keepsToLineage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A session that the peer hasn't answered is founded again after a succession, and what was sent in the earlier one turns out not delivered"
	)
	func foundsUnansweredSessionAgain() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A session that the peer has answered is not founded again, and presents the key with its next message"
	)
	func keepsAnsweredSession() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"If the peer accepted before the succession, its late answer arrives, nothing is lost, and the next message takes the key up there"
	)
	func takesLateAnswer() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Founding again withdraws the Welcomes of the earlier key that are still to be delivered, and no others"
	)
	func withdrawsEarlierWelcomes() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A new session presents the new key at once though the peer is silent"
	)
	func presentsKeyWithoutTurn() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"After only the KeyPackage is replaced, an unanswered session needs no founding again, and its Welcome can be accepted"
	)
	func keepsSessionOfReplacedKeyPackage() throws {
		Issue.record("unimplemented")
	}
}
