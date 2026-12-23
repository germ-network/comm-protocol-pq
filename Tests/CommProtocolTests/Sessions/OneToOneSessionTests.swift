import Foundation
import Testing

@testable import CommProtocol

struct OneToOneSessionTests {
	private let alice: Member
	/// Has succeeded an earlier key, so that its depth is not 0.
	private let bob: Member
	private let aliceScheme: InMemoryScheme
	private let bobScheme: InMemoryScheme

	init() throws {
		alice = try Member(Identity(seed: Data(repeating: 1, count: 32)), "alice")
		let firstBob = try Identity(
			seed: Data(repeating: 2, count: 32), claim: .atproto(bobDID))
		bob = try Member(firstBob.successor(seed: 3), "bob")
		aliceScheme = InMemoryScheme(of: alice, reading: bob)
		bobScheme = InMemoryScheme(of: bob, reading: alice)
	}

	/// Alice founds a session with Bob, from a KeyPackage read at `readAt`.
	private func found(readAt: Date = midnight) throws -> (
		session: OneToOneSession<InMemoryGroup>, welcome: OutgoingWelcome
	) {
		try #require(
			try aliceScheme.foundSession(
				from: alice.published, to: bob.published, readAt: readAt,
				introducing: sampleIntroduction))
	}

	/// Returns the group that Bob has after joining from `welcome`.
	private func join(_ welcome: OutgoingWelcome) throws -> InMemoryGroup {
		let body = try #require(welcome.deliverableBody(at: midnight))
		let inspected = try #require(bobScheme.inspect(body))
		return try #require(bobScheme.join(inspected, from: alice.record.record))
	}

	@Test(
		"A founded session seats both members, and keeps the depth of the peer at formation when its seat moves"
	)
	func seatsBothMembers() throws {
		var (session, welcome) = try found()
		#expect(session.ownSeat.descriptor == alice.identity.descriptor)
		#expect(session.peerSeat.descriptor == bob.identity.descriptor)
		let mismatched = CurrentKeyPackage(
			descriptor: bob.identity.descriptor, reference: alice.keyPackage.reference,
			record: alice.record.record)
		#expect(
			try aliceScheme.foundSession(
				from: mismatched, to: bob.published, readAt: midnight,
				introducing: sampleIntroduction) == nil)

		let peer = SenderContext(
			member: 1, lineage: bob.identity.descriptor.lineageID, formationDepth: 1)
		#expect(session.peer == peer)

		let later = try bob.identity.successor(seed: 4)
		var bobGroup = try join(welcome)
		let bobSession = try #require(
			OneToOneSession(
				bobGroup, ownSeat: session.peerSeat,
				peerDescriptor: alice.identity.descriptor))
		#expect(bobSession.peerSeat == session.ownSeat)
		#expect(
			bobSession.peer
				== SenderContext(
					member: 0, lineage: alice.identity.descriptor.lineageID,
					formationDepth: 0))
		for other in [later, bob.identity] {
			#expect(
				OneToOneSession(
					bobGroup, ownSeat: session.peerSeat,
					peerDescriptor: other.descriptor) == nil)
		}

		let key = Data("new key".utf8)
		let body = try bobGroup.protect(
			nil, movingTo: key,
			with: later.leafCredential(
				in: .oneToOne(groupID: bobGroup.ownLeaf.groupID), for: key))
		let leaf = try #require(try session.group.unprotect(body).committedLeaf)
		let verdict = session.peerSeat.checkCommit(to: leaf) { _ in later.descriptor }
		session.peerSeat = try #require(verdict.seat)
		#expect(session.peerSeat.descriptor.depth == 2)
		#expect(session.peer == peer)
	}

	@Test(
		"The Welcome opens for the recipient, with the introduction and the founder's KeyPackage"
	)
	func welcomeCarriesIntroduction() throws {
		let (session, welcome) = try found()
		#expect(welcome.relay == "bob.example.com")
		let body = try #require(welcome.deliverableBody(at: midnight))
		let inspected = try #require(bobScheme.inspect(body))
		#expect(inspected.groupID == session.group.ownLeaf.groupID)
		#expect(inspected.initiatorKeyPackage == alice.keyPackage.reference)
		#expect(
			try StrictCBOR.decode(Introduction.self, from: inspected.introduction)
				== sampleIntroduction)
	}

	@Test(
		"A Welcome is delivered up to one day after the peer's KeyPackage was read, and not later"
	)
	func withholdsStaleWelcome() throws {
		let (_, welcome) = try found()
		let body = try #require(welcome.deliverableBody(at: midnight))
		#expect(welcome.deliverableBody(at: midnight + day) == body)
		#expect(welcome.deliverableBody(at: midnight + day + 1) == nil)
	}

	@Test("No session is founded between two KeyPackages of one DID")
	func refusesOwnDID() throws {
		let otherLineage = try Identity(seed: Data(repeating: 5, count: 32))
		for identity in [
			alice.identity, try alice.identity.successor(seed: 6), otherLineage,
		] {
			let other = try Member(identity, "other")
			let scheme = InMemoryScheme(of: alice, reading: other)
			#expect(
				try scheme.foundSession(
					from: alice.published, to: other.published,
					readAt: midnight, introducing: sampleIntroduction) == nil)
		}
	}

	@Test("A session and its Welcome are the same after they are stored")
	func survivesStorage() throws {
		// Not a whole second, which a coder could round.
		let readAt = midnight + 0.7
		let (session, welcome) = try found(readAt: readAt)
		var bobGroup = try join(welcome)
		let frame = Data("frame".utf8)
		let body = try bobGroup.protect(frame)
		for var copy in try stored(session) {
			#expect(copy.ownSeat == session.ownSeat)
			#expect(copy.peerSeat == session.peerSeat)
			#expect(copy.peer == session.peer)
			#expect(copy.group.ownLeaf == session.group.ownLeaf)
			#expect(copy.group.peerLeaf == session.group.peerLeaf)
			#expect(try copy.group.unprotect(body).frame == frame)
		}
		for copy in try stored(welcome) {
			#expect(copy == welcome)
			#expect(
				copy.deliverableBody(at: readAt + day)
					== welcome.deliverableBody(at: midnight))
			#expect(copy.deliverableBody(at: readAt + day + 1) == nil)
		}
	}
}
