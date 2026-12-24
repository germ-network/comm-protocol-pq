import Foundation
import Testing

@testable import CommProtocol

struct RelayTests {
	/// What a frame carries for the books.
	private struct Frame: Codable {
		let seq: UInt64
		/// The highest frame received from the other member.
		let high: UInt64?
		let grants: [UInt64: Supply]
		let standingGrant: MailboxKey?
	}

	/// One of two members, driving its pool and book as an application would.
	private struct Member {
		let index: UInt64
		var pool: GrantPool
		var book: GrantBook
		var seq: UInt64 = 0
		var high: UInt64?

		init(
			index: UInt64, host: String, standingGrants: [MailboxKey],
			at relay: InMemoryRelay
		) async throws {
			self.index = index
			pool = GrantPool(relay: host)
			await relay.register(standingGrants: standingGrants, at: host)
			pool.add(standingGrants: standingGrants)
			let taken = pool.takeStandingGrant()
			book = GrantBook(
				ownIndex: index, memberCount: 2, standingGrant: try #require(taken))
			try await mint(at: relay)
		}

		mutating func mint(at relay: InMemoryRelay) async throws {
			let now = await relay.now
			pool.add(
				try await relay.mintGrants(
					pool.shortfall(below: 30, now: now),
					expiry: Grant.expiry(mintedAt: now), at: pool.relay))
		}

		/// Sends a frame to the other member, whose record names `host`.
		mutating func send(
			to host: String, through relay: InMemoryRelay
		) async throws -> DeliveryAddress {
			let now = await relay.now
			seq += 1
			let frame = try JSONEncoder().encode(
				Frame(
					seq: seq, high: high,
					grants: book.topUp(from: &pool, now: now),
					standingGrant: book.includeStandingGrant(inFrame: seq)))
			let taken = book.takeAddress(for: 1 - index, now: now)
			let address = try #require(taken)
			switch address {
			case .grant(let grant):
				try await relay.deliver(frame, to: grant)
			case .standingGrant(let key):
				try await relay.deliver(frame, toStandingGrant: key, at: host)
			}
			return address
		}

		/// Processes the frames waiting at `host`, and returns how many there were.
		mutating func receive(
			from host: String, through relay: InMemoryRelay
		) async throws -> Int {
			let entries = await relay.fetch(from: host)
			for entry in entries {
				let frame = try JSONDecoder().decode(Frame.self, from: entry.body)
				if case .key(let key) = entry.mailbox {
					book.recordDelivery(to: key, from: 1 - index)
				}
				book.receive(grants: frame.grants, from: 1 - index)
				if let key = frame.standingGrant {
					book.receive(
						standingGrant: key, from: 1 - index,
						inFrame: frame.seq)
				}
				if let confirmed = frame.high {
					book.recordConfirmation(ofFrame: confirmed, by: 1 - index)
				}
				high = max(high ?? 0, frame.seq)
			}
			await relay.acknowledge(entries, at: host)
			return entries.count
		}
	}

	/// Bob's relay "b", where he admits Alice.
	private func didRelay() -> some Relay {
		InMemoryRelay(
			now: midnight, admitted: [bobDID: [aliceDID]],
			isWelcome: { $0 == Data("welcome".utf8) })
	}

	private func signed(_ body: String, by sender: DID) throws -> Data {
		try JSONEncoder().encode(
			InMemoryRelay.SignedWelcome(sender: sender, body: Data(body.utf8)))
	}

	@Test("A DID mailbox refuses anything but a Welcome")
	func didMailboxRefusesNonWelcome() async throws {
		let relay = didRelay()
		await #expect(throws: InMemoryRelay.Refusal.notAWelcome) {
			try await relay.deliver(
				signedWelcome: signed("message", by: aliceDID),
				toDIDMailboxOf: bobDID, at: "b")
		}
		#expect(try await relay.fetch(from: "b") == [])

		let welcome = try signed("welcome", by: aliceDID)
		try await relay.deliver(signedWelcome: welcome, toDIDMailboxOf: bobDID, at: "b")
		let entries = try await relay.fetch(from: "b")
		#expect(entries.map(\.mailbox) == [.did(aliceDID)])
		#expect(entries.map(\.body) == [welcome])
	}

	@Test("A DID mailbox refuses a sender the recipient does not admit")
	func didMailboxRefusesUnadmittedSender() async throws {
		let relay = didRelay()
		await #expect(throws: InMemoryRelay.Refusal.notAdmitted) {
			try await relay.deliver(
				signedWelcome: signed("welcome", by: DID("did:plc:mallory")!),
				toDIDMailboxOf: bobDID,
				at: "b")
		}
		#expect(try await relay.fetch(from: "b") == [])
	}

	@Test(
		"Two members reach each other through grants, then standing grants, across a relay change"
	)
	func membersStayReachableAcrossRelayChange() async throws {
		let relay = InMemoryRelay(now: midnight, isWelcome: { _ in false })
		var alice = try await Member(
			index: 0, host: "a",
			standingGrants: [MailboxKey(number: 201), MailboxKey(number: 202)],
			at: relay)
		var bob = try await Member(
			index: 1, host: "b", standingGrants: [MailboxKey(number: 203)], at: relay)

		// Alice founds, and Bob answers from her Introduction alone.
		bob.book.receive(
			grants: alice.book.topUp(from: &alice.pool, now: midnight), from: 0)
		bob.book.receive(introducedStandingGrant: alice.book.standingGrant, from: 0)
		alice.book.recordJoin(by: 1, introducedWith: alice.book.standingGrant)
		var used: [DeliveryAddress] = []
		for _ in 1...9 {
			used.append(try await bob.send(to: "a", through: relay))
		}
		#expect(used.compactMap(\.grant).count == 8)
		#expect(used.last == .standingGrant(alice.book.standingGrant))
		#expect(try await alice.receive(from: "a", through: relay) == 9)

		// Alice's next frame brings Bob a new supply, through one of his grants.
		#expect(try await alice.send(to: "b", through: relay).grant?.host == "b")
		#expect(try await bob.receive(from: "b", through: relay) == 1)

		// Alice moves while Bob still holds grants for her old relay.
		await relay.register(
			standingGrants: alice.pool.standingGrants
				+ alice.book.registeredStandingGrants,
			at: "c")
		alice.pool.changeRelay(to: "c")
		try await alice.mint(at: relay)
		used = []
		for _ in 1...9 {
			used.append(try await bob.send(to: "c", through: relay))
		}
		#expect(used.compactMap(\.grant?.host) == Array(repeating: "a", count: 8))
		#expect(used.last == .standingGrant(alice.book.standingGrant))
		#expect(try await alice.receive(from: "a", through: relay) == 8)
		#expect(try await alice.receive(from: "c", through: relay) == 1)

		// Her next frame hands out grants for the new one.
		_ = try await alice.send(to: "b", through: relay)
		#expect(try await bob.receive(from: "b", through: relay) == 1)
		#expect(try await bob.send(to: "c", through: relay).grant?.host == "c")
		#expect(try await alice.receive(from: "c", through: relay) == 1)
		#expect(alice.pool.formerRelays == ["a": midnight + 30 * day])

		// Once Bob has acknowledged a replacement, her first standing grant can go.
		let first = alice.book.standingGrant
		let taken = alice.pool.takeStandingGrant()
		let second = try #require(taken)
		alice.book.replaceStandingGrant(with: second, now: midnight)
		_ = try await alice.send(to: "b", through: relay)
		#expect(alice.book.standingGrantsToUnregister(now: midnight) == [])
		#expect(try await bob.receive(from: "b", through: relay) == 1)
		_ = try await bob.send(to: "c", through: relay)
		#expect(try await alice.receive(from: "c", through: relay) == 1)
		#expect(alice.book.standingGrantsToUnregister(now: midnight) == [first])
		await relay.unregister(standingGrants: [first], at: "c")
		alice.book.forgetReplacedStandingGrant(first)
		await #expect(throws: InMemoryRelay.Refusal.unknownMailbox) {
			try await relay.deliver(Data(), toStandingGrant: first, at: "c")
		}

		// After a month of silence only the standing grants are left, and they are enough.
		await relay.advance(by: 30 * day)
		try await alice.mint(at: relay)
		#expect(try await bob.send(to: "c", through: relay) == .standingGrant(second))
		#expect(try await alice.receive(from: "c", through: relay) == 1)
		#expect(
			try await alice.send(to: "b", through: relay)
				== .standingGrant(bob.book.standingGrant))
		#expect(try await bob.receive(from: "b", through: relay) == 1)
		#expect(try await bob.send(to: "c", through: relay).grant?.host == "c")
	}

	@Test(
		"An entry is kept past its grant's expiry until acknowledged or the absence horizon passes"
	)
	func entriesOutliveGrantExpiry() async throws {
		let relay = InMemoryRelay(now: midnight, isWelcome: { _ in false })
		let grants = try await relay.mintGrants(
			2, expiry: Grant.expiry(mintedAt: midnight), at: "a")
		let elsewhere = Grant(key: grants[0].key, host: "b", expiry: grants[0].expiry)
		await #expect(throws: InMemoryRelay.Refusal.unknownMailbox) {
			try await relay.deliver(Data("message".utf8), to: elsewhere)
		}
		await relay.advance(by: 30 * day - 1)
		for grant in grants {
			try await relay.deliver(Data("message".utf8), to: grant)
		}
		await relay.advance(by: 1)
		await #expect(throws: InMemoryRelay.Refusal.expired) {
			try await relay.deliver(Data("message".utf8), to: grants[0])
		}

		let entries = await relay.fetch(from: "a")
		#expect(entries.map(\.mailbox) == grants.map { .key($0.key) })
		await relay.acknowledge([entries[0]], at: "a")
		await relay.advance(by: Retention.absenceHorizon - 2)
		#expect(await relay.fetch(from: "a") == [entries[1]])
		await relay.advance(by: 1)
		#expect(await relay.fetch(from: "a") == [])
	}
}

extension DeliveryAddress {
	fileprivate var grant: Grant? {
		if case .grant(let grant) = self { grant } else { nil }
	}
}
