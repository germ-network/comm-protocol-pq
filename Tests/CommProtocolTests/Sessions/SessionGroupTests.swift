import Foundation
import Testing

@testable import CommProtocol

/// What callers rely on from any session scheme, shown for the test double.
struct SessionGroupTests {
	private let alice: Member
	private let bob: Member
	private let frame = Data("frame".utf8)

	init() throws {
		alice = try Member(Identity(seed: Data(repeating: 1, count: 32)), "alice")
		bob = try Member(
			Identity(seed: Data(repeating: 2, count: 32), claim: .atproto(bobDID)),
			"bob")
	}

	/// Returns the two members' states of a new group that Alice made.
	private func makeGroup() throws -> (alice: InMemoryGroup, bob: InMemoryGroup) {
		let scheme = InMemoryScheme(of: bob, reading: alice)
		let (group, welcome) = try InMemoryScheme(of: alice, reading: bob).makeGroup(
			from: alice.published, to: bob.published, introduction: Data())
		let inspected = try #require(scheme.inspect(welcome))
		return (group, try #require(scheme.join(inspected, from: alice.record.record)))
	}

	@Test("A Welcome gives no group with a KeyPackage other than the one it names")
	func joinsOnlyWithNamedKeyPackage() throws {
		let other = try Member(alice.identity, "other")
		let scheme = InMemoryScheme(of: bob, reading: alice, other)
		let welcome = try InMemoryScheme(of: alice, reading: bob).makeGroup(
			from: alice.published, to: bob.published, introduction: Data()
		).welcome
		let inspected = try #require(scheme.inspect(welcome))
		#expect(scheme.join(inspected, from: other.record.record) == nil)
		#expect(scheme.join(inspected, from: alice.record.record) != nil)
	}

	@Test("A frame reaches the other member once, and opens in no other group")
	func carriesFramesOnce() throws {
		var (alice, bob) = try makeGroup()
		var (_, otherBob) = try makeGroup()
		let body = try alice.protect(frame)
		#expect(throws: (any Error).self) { try otherBob.unprotect(body) }
		#expect(throws: (any Error).self) { try alice.unprotect(body) }
		#expect(
			try bob.unprotect(body) == UnprotectedBody(frame: frame, committedLeaf: nil)
		)
		#expect(throws: (any Error).self) { try bob.unprotect(body) }

		let reply = try bob.protect(frame)
		#expect(try alice.unprotect(reply).frame == frame)
	}

	@Test(
		"A commit whose leaf is refused leaves no trace if the copy it was applied to is dropped"
	)
	func discardedCopyLeavesNoTrace() throws {
		var (alice, bob) = try makeGroup()
		let bobDescriptor = self.bob.identity.descriptor
		let seat = try #require(
			Seat.checkEntry(of: alice.peerLeaf, beside: nil) { _ in bobDescriptor }.seat
		)
		let leaf = alice.peerLeaf
		let key = Data("new key".utf8)
		let body = try bob.protect(
			frame, movingTo: key, with: self.alice.identity.leafCredential(for: key))

		var copy = alice
		let opened = try copy.unprotect(body)
		let committedLeaf = try #require(opened.committedLeaf)
		#expect(copy.peerLeaf == committedLeaf)
		#expect(copy.peerLeaf != leaf)
		#expect(
			seat.checkCommit(to: committedLeaf) { _ in bobDescriptor } == .invalid)

		#expect(alice.peerLeaf == leaf)
		#expect(try alice.unprotect(body) == opened)
	}
}
