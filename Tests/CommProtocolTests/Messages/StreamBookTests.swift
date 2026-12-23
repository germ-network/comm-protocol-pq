import Foundation
import Testing

@testable import CommProtocol

struct StreamBookTests {
	@Test("Frames are numbered from 1 without a gap, also after the stream was stored")
	func numbersSentFrames() throws {
		Issue.record("unimplemented")
	}

	@Test("A view holds the numbers taken, whatever order they came in")
	func holdsNumbersTakenInAnyOrder() {
		Issue.record("unimplemented")
	}

	@Test("Two frames with one number are both taken")
	func takesRepeatedNumbers() {
		Issue.record("unimplemented")
	}

	@Test("Only a number above every one held is the highest")
	func tellsTheHighest() {
		Issue.record("unimplemented")
	}

	@Test("The numbers 0 and 2^64 - 1 are taken, and leave the ones between missing")
	func takesExtremeNumbers() {
		Issue.record("unimplemented")
	}

	@Test("Each member's stream has its own view")
	func keepsMembersApart() {
		Issue.record("unimplemented")
	}

	@Test("A stream continues in sessions formed with any descriptor of its lineage")
	func continuesAcrossSuccessions() {
		Issue.record("unimplemented")
	}

	@Test(
		"After a change of lineage, every session of the new lineage is taken, and none of the old"
	)
	func startsTheNewLineagesStream() {
		Issue.record("unimplemented")
	}

	@Test("A frame outside the view changes nothing in it")
	func leavesTheViewAloneWhenRefusing() {
		Issue.record("unimplemented")
	}

	@Test(
		"A view reopened in the same lineage is empty, and takes frames from any number on"
	)
	func reopensEmpty() {
		Issue.record("unimplemented")
	}

	@Test(
		"A reopened view refuses sessions formed before the new descriptor, and takes later ones"
	)
	func reopenedViewRefusesOldSessions() {
		Issue.record("unimplemented")
	}

	@Test("A reopened view takes a late frame numbered below its first")
	func reopenedViewTakesLateFrames() {
		Issue.record("unimplemented")
	}

	@Test("A change accepted before any frame came still refuses the old sessions")
	func refusesOldSessionsThatNeverSent() {
		Issue.record("unimplemented")
	}

	@Test(
		"Closing a stream counts its holes from 1, or in a reopened view from its first frame"
	)
	func countsHolesOfClosedViews() {
		Issue.record("unimplemented")
	}

	@Test("Each view of a member's stream is ordered after the one it replaces")
	func ordersViews() {
		Issue.record("unimplemented")
	}

	@Test(
		"A stored book goes on where it was, with a reopened view still refusing old sessions"
	)
	func survivesStorage() throws {
		Issue.record("unimplemented")
	}
}
