import Foundation
import Testing

@testable import CommProtocol

extension WelcomeBook {
	/// Opens a Welcome by `scheme`, or returns `nil` if there is nothing to keep of it.
	fileprivate mutating func open(
		_ body: Data, isAdmitted: Bool, by scheme: InMemoryScheme
	) -> InspectedWelcome? {
		scheme.inspect(body).flatMap { admit($0, isAdmitted: isAdmitted) ? $0 : nil }
	}
}

extension WelcomeDecision {
	fileprivate var accepted: (session: OneToOneSession<Group>, introduction: Introduction)? {
		if case .accepted(let session, let introduction) = self {
			(session, introduction)
		} else {
			nil
		}
	}

	fileprivate var isRefused: Bool {
		if case .refused = self { true } else { false }
	}

	fileprivate var isHeld: Bool {
		if case .held = self { true } else { false }
	}
}

struct WelcomeBookTests {
	/// Founds the sessions.
	private let alice: Member
	/// Receives the Welcomes.
	private let bob: Member
	/// Bob's scheme.
	private let scheme: InMemoryScheme
	/// Alice's key at first contact.
	private let reading: KeyRecordReading
	private let pin: Pin

	init() throws {
		alice = try Member(Identity(seed: Data(repeating: 1, count: 32)), "alice")
		bob = try Member(
			Identity(seed: Data(repeating: 2, count: 32), claim: .atproto(bobDID)),
			"bob")
		scheme = InMemoryScheme(of: bob, reading: alice)
		reading = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try alice.identity.keyRecord(at: 3)],
				comparedWith: nil))
		pin = try #require(reading.acceptedPin)
	}

	/// Returns a Welcome from Alice to `recipient`, or to Bob.
	private func makeWelcome(
		to recipient: Member? = nil, carrying introduction: Data? = nil,
		requiring credentialTypes: Set<UInt16> = [0xF001]
	) throws -> Data {
		let recipient = recipient ?? bob
		var scheme = InMemoryScheme(of: alice, reading: recipient)
		scheme.requiredCredentialTypes = credentialTypes
		return try scheme.makeGroup(
			from: alice.published, to: recipient.published,
			introduction: introduction ?? StrictCBOR.encode(sampleIntroduction)
		).welcome
	}

	/// Opens `body`, or a new Welcome from Alice to Bob, in `book`.
	private func openWelcome(
		_ body: Data? = nil, in book: inout WelcomeBook, by scheme: InMemoryScheme? = nil
	) throws -> InspectedWelcome {
		let welcome = book.open(
			try body ?? makeWelcome(), isAdmitted: true, by: scheme ?? self.scheme)
		return try #require(welcome)
	}

	/// Accepts `welcome` as Bob, with everything as it should be except for what the arguments
	/// change.
	private func accept(
		_ welcome: InspectedWelcome, in book: inout WelcomeBook, isAdmitted: Bool = true,
		from founders: [Member]? = nil, under keyReading: KeyRecordReading?,
		as own: [IdentityDescriptor]? = nil, by scheme: InMemoryScheme? = nil
	) throws -> WelcomeDecision<InMemoryGroup> {
		let records = try (founders ?? [alice]).map {
			try #require(ReplacedKeyPackageRecord($0.record))
		}
		return book.accept(
			welcome, isAdmitted: isAdmitted, from: records, under: keyReading,
			as: own ?? [bob.identity.descriptor], by: scheme ?? self.scheme)
	}

	/// Reads the later key record of `identity` against Alice's pin.
	private func readChange(
		to identity: Identity, through hops: [SuccessionHop] = []
	) throws -> KeyRecordReading {
		try #require(
			KeyRecordReading(
				of: aliceDID,
				from: [try identity.keyRecord(through: hops, counter: 2, at: 4)],
				comparedWith: pin))
	}

	// MARK: Opening

	@Test("A Welcome opens with what it names, and nothing is recorded")
	func opensWelcome() throws {
		var book = WelcomeBook()
		let body = try makeWelcome()
		let welcome = try openWelcome(body, in: &book)
		let named = try #require(scheme.inspect(body))
		#expect(welcome.groupID == named.groupID)
		#expect(welcome.initiatorKeyPackage == alice.keyPackage.reference)
		#expect(try welcome.introduction == StrictCBOR.encode(sampleIntroduction))
		#expect(try openWelcome(body, in: &book).groupID == named.groupID)
	}

	@Test("A Welcome to a KeyPackage of another member is discarded, with nothing recorded")
	func discardsUnopenable() throws {
		var book = WelcomeBook()
		let other = try Member(bob.identity, "other")
		let body = try makeWelcome(to: other)
		#expect(book.open(body, isAdmitted: true, by: scheme) == nil)
		#expect(book.open(body, isAdmitted: false, by: scheme) == nil)
		#expect(book.open(Data("garbage".utf8), isAdmitted: true, by: scheme) == nil)
		#expect(book.open(body, isAdmitted: true, by: InMemoryScheme(of: other)) != nil)
	}

	@Test("A Welcome from an initiator that the contact policy does not admit is disposed of")
	func disposesUnadmitted() throws {
		var book = WelcomeBook()
		let body = try makeWelcome()
		#expect(book.open(body, isAdmitted: false, by: scheme) == nil)
		#expect(book.open(body, isAdmitted: true, by: scheme) == nil)
	}

	@Test("A Welcome whose introduction does not parse is disposed of")
	func disposesUnparsableIntroduction() throws {
		var book = WelcomeBook()
		let body = try makeWelcome(carrying: CBORItem.map([]).encoding)
		#expect(book.open(body, isAdmitted: true, by: scheme) == nil)

		// Only the introduction is at fault, so what refuses this one is the record.
		let broken = try #require(scheme.inspect(body))
		let mended = InspectedWelcome(
			groupID: broken.groupID, initiatorKeyPackage: broken.initiatorKeyPackage,
			introduction: try StrictCBOR.encode(sampleIntroduction),
			joinState: broken.joinState)
		#expect(try accept(mended, in: &book, under: reading).isRefused)
		var newBook = WelcomeBook()
		#expect(try accept(broken, in: &newBook, under: reading).isRefused)
		#expect(try accept(mended, in: &newBook, under: reading).isRefused)
		newBook = WelcomeBook()
		#expect(try accept(mended, in: &newBook, under: reading).accepted != nil)
	}

	// MARK: Accepting

	@Test("Accepting gives a session that talks with the founder's, and the introduction")
	func acceptsCurrentKeyPackage() throws {
		var book = WelcomeBook()
		var (founded, outgoing) = try #require(
			try InMemoryScheme(of: alice, reading: bob).makeSession(
				from: alice.published, to: bob.published, readAt: midnight,
				introducing: sampleIntroduction))
		let body = try #require(outgoing.deliverableBody(at: midnight))
		let welcome = try openWelcome(body, in: &book)
		var (session, introduction) = try #require(
			try accept(welcome, in: &book, under: reading).accepted)

		#expect(introduction == sampleIntroduction)
		#expect(session.ownSeat == founded.peerSeat)
		#expect(session.peerSeat == founded.ownSeat)
		#expect(session.peer.member == 0)
		let frame = Data("frame".utf8)
		let question = try founded.group.protect(frame)
		#expect(try session.group.unprotect(question).frame == frame)
		let answer = try session.group.protect(frame)
		#expect(try founded.group.unprotect(answer).frame == frame)
	}

	@Test("A Welcome that names a replaced KeyPackage is accepted with the record that held it")
	func acceptsReplacedKeyPackage() throws {
		var book = WelcomeBook()
		let welcome = try openWelcome(in: &book)
		let current = try Member(alice.identity, "current", counter: 2)
		let scheme = InMemoryScheme(of: bob, reading: alice, current)
		#expect(
			try accept(
				welcome, in: &book, from: [current], under: reading, by: scheme
			).isHeld)
		let (session, _) = try #require(
			try accept(
				welcome, in: &book, from: [current, alice], under: reading,
				by: scheme
			).accepted)
		#expect(session.peerSeat.descriptor == alice.identity.descriptor)
	}

	@Test(
		"A Welcome to a KeyPackage of an earlier identity key of this member is accepted in its lineage, and refused from another"
	)
	func acceptsAfterOwnSuccession() throws {
		let earlier = bob.identity.descriptor
		let successor = try bob.identity.successor(seed: 3).descriptor
		let otherLineage = try Identity(
			seed: Data(repeating: 4, count: 32), claim: .atproto(bobDID)
		).descriptor

		var book = WelcomeBook()
		let welcome = try openWelcome(in: &book)
		let (session, _) = try #require(
			try accept(
				welcome, in: &book, under: reading, as: [successor, earlier]
			).accepted)
		#expect(session.ownSeat.descriptor == earlier)

		let another = try openWelcome(in: &book)
		#expect(
			try accept(another, in: &book, under: reading, as: [otherLineage])
				.isRefused)
	}

	@Test("A held Welcome is accepted after the private keys of its KeyPackage are deleted")
	func acceptsAfterKeysAreDeleted() throws {
		var book = WelcomeBook()
		let body = try makeWelcome()
		let welcome = try openWelcome(body, in: &book)
		var scheme = scheme
		scheme.held = []
		#expect(book.open(body, isAdmitted: true, by: scheme) == nil)
		for copy in try stored(welcome) {
			#expect(copy == welcome)
			var book = book
			#expect(
				try accept(copy, in: &book, under: reading, by: scheme).accepted
					!= nil)
		}
	}

	@Test(
		"A Welcome is refused once the contact policy no longer admits the initiator, even if it would be held"
	)
	func refusesUnadmitted() throws {
		for keyReading in [reading, nil] {
			var book = WelcomeBook()
			let welcome = try openWelcome(in: &book)
			#expect(
				try accept(
					welcome, in: &book, isAdmitted: false, under: keyReading
				).isRefused)
			#expect(try accept(welcome, in: &book, under: reading).isRefused)
		}
	}

	@Test(
		"A Welcome is refused if a succession replaced the initiator's identity key after it was opened"
	)
	func refusesAfterSuccession() throws {
		var book = WelcomeBook()
		let welcome = try openWelcome(in: &book)
		let successor = try alice.identity.successor(seed: 3)
		let changed = try readChange(
			to: successor, through: [alice.identity.hop(to: successor)])
		#expect(changed.acceptedPin != nil)
		#expect(try accept(welcome, in: &book, under: changed).isRefused)
		#expect(try accept(welcome, in: &book, under: reading).isRefused)
	}

	@Test("A Welcome that the scheme cannot join is refused")
	func refusesUnjoinable() throws {
		var book = WelcomeBook()
		let welcome = try openWelcome(in: &book)
		let broken = InspectedWelcome(
			groupID: welcome.groupID, initiatorKeyPackage: welcome.initiatorKeyPackage,
			introduction: welcome.introduction, joinState: Data())
		#expect(try accept(broken, in: &book, under: reading).isRefused)
		#expect(try accept(welcome, in: &book, under: reading).isRefused)
	}

	@Test("A Welcome to a group whose leaves are invalid in it, or both of one DID, is refused")
	func refusesInvalidLeaves() throws {
		let stranger = try Identity(seed: Data(repeating: 3, count: 32))
		let forged = try bob.identity.keyPackage(
			"forged",
			credential: stranger.forgedLeafCredential(naming: bob.identity.descriptor))
		let cases: KeyValuePairs<String, (recipient: Member, required: Set<UInt16>)> = [
			"required credential types": (bob, []),
			"own leaf": (
				try Member(bob.identity, "forged", keyPackage: forged), [0xF001]
			),
			"one DID": (try Member(stranger, "stranger"), [0xF001]),
		]
		for (fault, (recipient, required)) in cases {
			var book = WelcomeBook()
			let scheme = InMemoryScheme(of: recipient, reading: alice)
			let body = try makeWelcome(to: recipient, requiring: required)
			let welcome = try openWelcome(body, in: &book, by: scheme)
			#expect(
				try accept(
					welcome, in: &book, under: reading,
					as: [recipient.identity.descriptor], by: scheme
				).isRefused, "\(fault)")
			#expect(book.open(body, isAdmitted: true, by: scheme) == nil, "\(fault)")
		}
	}

	// MARK: Holding

	@Test(
		"A Welcome is held while no monitor has the KeyPackage it names, and accepted once one does"
	)
	func holdsWithoutRecord() throws {
		var book = WelcomeBook()
		let welcome = try openWelcome(in: &book)
		for _ in 1...2 {
			#expect(try accept(welcome, in: &book, from: [], under: reading).isHeld)
		}
		#expect(try accept(welcome, in: &book, under: reading).accepted != nil)
	}

	@Test("A Welcome is held while the initiator's key record is missing, unendorsed or stale")
	func holdsWithoutIdentityKey() throws {
		var book = WelcomeBook()
		let welcome = try openWelcome(in: &book)
		// Their pins have the right key, so that nothing else holds the Welcome.
		for keyReading: KeyRecordReading? in [
			nil, .unendorsed([], holding: pin, accepting: pin), .stale(accepting: pin),
		] {
			#expect(try accept(welcome, in: &book, under: keyReading).isHeld)
		}
		#expect(try accept(welcome, in: &book, under: reading).accepted != nil)
	}

	@Test(
		"A Welcome is held, and not accepted, after a discontinuous change of the initiator's identity key"
	)
	func holdsAfterDiscontinuousChange() throws {
		var book = WelcomeBook()
		let welcome = try openWelcome(in: &book)
		let changed = try readChange(to: Identity(seed: Data(repeating: 3, count: 32)))
		guard case .discontinuous = changed else {
			Issue.record("Not discontinuous")
			return
		}
		#expect(try accept(welcome, in: &book, under: changed).isHeld)
		// It wasn't recorded.
		#expect(try accept(welcome, in: &book, under: reading).accepted != nil)
	}

	// MARK: Replays

	@Test("A repeat of a Welcome that was accepted, refused or disposed of is discarded")
	func discardsReplays() throws {
		var book = WelcomeBook()
		let bodies = try (1...3).map { _ in try makeWelcome() }
		let welcomes = try bodies.map { try openWelcome($0, in: &book) }
		#expect(try accept(welcomes[0], in: &book, under: reading).accepted != nil)
		#expect(
			try accept(welcomes[1], in: &book, isAdmitted: false, under: reading)
				.isRefused)
		for (index, body) in bodies.enumerated() {
			let isWaiting = index == 2
			#expect(
				(book.open(body, isAdmitted: true, by: scheme) != nil) == isWaiting)
		}
		book.dispose(of: welcomes[2])
		#expect(book.open(bodies[2], isAdmitted: true, by: scheme) == nil)
	}

	@Test(
		"A second copy that was opened before the first was accepted or disposed of is refused"
	)
	func refusesSecondCopy() throws {
		for isAccepted in [true, false] {
			var book = WelcomeBook()
			let body = try makeWelcome()
			let first = try openWelcome(body, in: &book)
			let second = try openWelcome(body, in: &book)
			if isAccepted {
				#expect(
					try accept(first, in: &book, under: reading).accepted != nil
				)
			} else {
				book.dispose(of: first)
			}
			#expect(try accept(second, in: &book, under: reading).isRefused)
		}
	}

	@Test("A stored book still discards repeats")
	func survivesStorage() throws {
		var book = WelcomeBook()
		let bodies = try (1...3).map { _ in try makeWelcome() }
		for body in bodies.dropLast() {
			book.dispose(
				of: try openWelcome(body, in: &book))
		}
		for var copy in try stored(book) {
			for body in bodies.dropLast() {
				#expect(copy.open(body, isAdmitted: true, by: scheme) == nil)
			}
			#expect(copy.open(bodies[2], isAdmitted: true, by: scheme) != nil)
		}
	}
}
