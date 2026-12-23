import Foundation
import Testing

@testable import CommProtocol

struct SentStreamTests {
	@Test("Frames are numbered from 1 without a gap, also after the stream was stored")
	func numbersFrames() {
		Issue.record("unimplemented")
	}

	// MARK: Confirmation and loss

	@Test(
		"Every frame in the window is confirmed or, if marked missing, lost, and is told once"
	)
	func settlesFramesInTheWindow() {
		Issue.record("unimplemented")
	}

	@Test("A frame below the window or above the highest number is neither confirmed nor lost")
	func leavesFramesOutsideTheWindow() {
		Issue.record("unimplemented")
	}

	@Test("A confirmed frame stays confirmed when a later entry marks it missing")
	func keepsConfirmation() {
		Issue.record("unimplemented")
	}

	@Test("A lost frame that arrives after all is confirmed")
	func confirmsLostFrames() {
		Issue.record("unimplemented")
	}

	@Test(
		"Any sequence of frames, entries and changes settles and acknowledges what the procedure does"
	)
	func followsTheProcedureInAnySequence() {
		Issue.record("unimplemented")
	}

	@Test("An entry counts only for frames sent to the lineage it comes from")
	func ignoresOtherLineagesOfTheAcker() {
		Issue.record("unimplemented")
	}

	@Test("An entry on a session where this member has another lineage is about another stream")
	func ignoresEntriesForAnotherOwnLineage() {
		Issue.record("unimplemented")
	}

	@Test("Entries for other members and for indexes outside the cohort are ignored")
	func readsOnlyItsOwnEntry() {
		Issue.record("unimplemented")
	}

	@Test("A frame is confirmed or lost for each member apart")
	func keepsMembersApart() {
		Issue.record("unimplemented")
	}

	@Test(
		"After a discontinuous change, no entry changes a frame sent before it, in any lineage"
	)
	func closesFrames() {
		Issue.record("unimplemented")
	}

	@Test("A frame confirmed by or closed for every member is no longer stored")
	func forgetsSettledFrames() {
		Issue.record("unimplemented")
	}

	// MARK: Acknowledging

	@Test("An entry is on every frame until its member confirms one that carried its value")
	func repeatsAnEntryUntilConfirmed() {
		Issue.record("unimplemented")
	}

	@Test("An entry whose value changed is sent until the new value is confirmed")
	func sendsAChangedEntryAgain() {
		Issue.record("unimplemented")
	}

	@Test("Only the member an entry is about stops it")
	func ignoresConfirmationByOthers() {
		Issue.record("unimplemented")
	}

	@Test(
		"Itself, a member it has heard nothing from and a lineage it has no view of get no entry"
	)
	func omitsEntriesItMustNotSend() {
		Issue.record("unimplemented")
	}

	@Test("After a discontinuous change, no frame sent before it can stop an entry")
	func acknowledgesTheNewStreamAfresh() {
		Issue.record("unimplemented")
	}

	@Test("A stored stream goes on where it was, on both sides")
	func survivesStorage() {
		Issue.record("unimplemented")
	}

	@Test(
		"A standing grant is sent until a frame that carried it is confirmed, not only passed"
	)
	func endsAStandingGrant() {
		Issue.record("unimplemented")
	}
}
