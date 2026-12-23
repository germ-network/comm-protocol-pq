import Foundation
import Testing

@testable import CommProtocol

@Suite("Writing before the first answer")
struct ConversationFirstContactTests {
	/// How what the founder sends reaches the peer.
	enum Arrival: CaseIterable {
		case afterWelcome, beforeWelcome, twice
	}

	// MARK: Through the DID mailbox

	@Test(
		"What the founder writes before any answer arrives once the peer accepts, in order and acknowledged",
		arguments: Arrival.allCases)
	func writesBeforeAnswer(_ arrival: Arrival) throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Messages take the DID mailbox only until the peer's first grants or standing grant arrive"
	)
	func leavesDIDMailbox() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A message at the DID mailbox of a peer that isn't admitted is ignored, though its session would open it, and one at the standing grant is not"
	)
	func enforcesPolicy() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Once a Welcome is declined, refused, not admitted or expired and none waits, nothing the DID mailbox brought for it stays"
	)
	func discardsWithWelcome() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"While another Welcome waits, what the DID mailbox brought stays, and arrives when that is accepted"
	)
	func keepsForOtherWelcome() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"While this member is in a session, a commit from the DID mailbox that waits for a key and the message behind it stay when another Welcome is declined"
	)
	func keepsForSession() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"What the DID mailbox brought stalls nothing before this member is in a session, and does after"
	)
	func stallsOnlyInSession() throws {
		Issue.record("unimplemented")
	}

	// MARK: In the Welcome

	@Test(
		"A first message in the Welcome arrives with the session, counts as the founder's first frame, and is acknowledged"
	)
	func bringsFirstMessage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Two members that found sessions at once, each with a first message, both have both, and both are acknowledged"
	)
	func bringsFirstMessagesInGlare() throws {
		Issue.record("unimplemented")
	}

	@Test("A first message can be sent through a standing grant and in a thread")
	func bringsFirstMessageToAcquaintance() throws {
		Issue.record("unimplemented")
	}

	@Test("A first frame that doesn't parse shows nothing, and its session is accepted")
	func acceptsUnreadableFirstFrame() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"The first message of a Welcome that is declined or refused is never in the conversation"
	)
	func hidesDeclinedFirstMessage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A first message can be shown before accepting only while the Welcome could be accepted, and showing it changes nothing"
	)
	func showsFirstMessage() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A first message that is the first news of a discontinuous change is in the new stream, not doubtful"
	)
	func bringsFirstMessageWithNewKey() throws {
		Issue.record("unimplemented")
	}
}
