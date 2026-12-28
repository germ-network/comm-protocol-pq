import Foundation
import Testing

@testable import CommProtocol

struct KeyRecordReadingTests {
	/// Returns a genesis of Alice's and its successors, with these authorities.
	private func chain(_ authorities: DID?...) throws -> [Identity] {
		var chain = [
			try Identity(seed: Data(repeating: 1, count: 32), authority: authorities[0])
		]
		for (index, authority) in authorities.enumerated().dropFirst() {
			chain.append(
				try chain[index - 1].successor(
					seed: UInt8(index + 1), authority: authority))
		}
		return chain
	}

	/// Returns the genesis of another lineage of Alice's.
	private func otherLineage(_ seed: UInt8) throws -> Identity {
		try Identity(seed: Data(repeating: seed, count: 32))
	}

	/// Returns the hops from each identity to the next.
	private func hops(_ chain: [Identity]) throws -> [SuccessionHop] {
		try zip(chain, chain.dropFirst()).map { try $0.hop(to: $1) }
	}

	/// Returns the hop with its signatures exchanged, so that neither is good.
	private func invalid(_ hop: SuccessionHop) -> SuccessionHop {
		SuccessionHop(
			predecessor: hop.predecessor,
			proof: SuccessionProof(
				from: hop.proof.from, to: hop.proof.to,
				fromSignature: hop.proof.toSignature,
				toSignature: hop.proof.fromSignature))
	}

	/// Returns a TID that is later for a higher `number`, up to 31.
	private func revision(_ number: Int) -> String {
		"3l2222222222" + String(Array("234567abcdefghijklmnopqrstuvwxyz")[number])
	}

	/// Returns the record of `identity`, well signed whatever the other arguments are.
	///
	/// - Parameter versions: Those above 1 get an empty signature, as one that this library
	///   doesn't know.
	private func published(
		_ identity: Identity, through hops: [CurrentKeyRecord.Hop], counter: UInt64 = 1,
		did: DID = aliceDID, versions: [UInt16] = [1], in repository: DID = aliceDID,
		path: RecordPath = .currentKey(.suite1), cid: String? = nil, at revision: String
	) throws -> VerifiedRecord<CurrentKeyRecord> {
		var signatures = Dictionary(uniqueKeysWithValues: versions.map { ($0, Data()) })
		signatures[1] = try identity.key.signature(
			under: .keyRecord,
			over: CurrentKeyRecord.signatureInputs(
				versions: versions, descriptor: identity.descriptor,
				proofs: hops.map(\.proof), did: did, counter: counter))
		let record = CurrentKeyRecord(
			identityDescriptor: try StrictCBOR.encode(identity.descriptor),
			succession: hops, did: did, counter: counter, signatures: signatures)
		return VerifiedRecord(
			record, in: repository, at: path, cid: cid ?? "record \(counter)",
			revision: revision)
	}

	private func published(
		_ identity: Identity, through hops: [SuccessionHop] = [], counter: UInt64 = 1,
		did: DID = aliceDID, versions: [UInt16] = [1], in repository: DID = aliceDID,
		path: RecordPath = .currentKey(.suite1), cid: String? = nil, at revision: String
	) throws -> VerifiedRecord<CurrentKeyRecord> {
		try published(
			identity, through: hops.map(CurrentKeyRecord.Hop.init), counter: counter,
			did: did, versions: versions, in: repository, path: path, cid: cid,
			at: revision)
	}

	/// Returns every order of `records`.
	private func orders(
		of records: [VerifiedRecord<CurrentKeyRecord>]
	) -> [[VerifiedRecord<CurrentKeyRecord>]] {
		guard records.count > 1 else { return [records] }
		return records.indices.flatMap { index in
			var others = records
			let first = others.remove(at: index)
			return orders(of: others).map { [first] + $0 }
		}
	}

	/// Reads records of Alice.
	private func read(
		_ records: [VerifiedRecord<CurrentKeyRecord>], pin: Pin? = nil,
		isEndorsed: (SuccessionHop) -> Bool = { _ in true }
	) -> KeyRecordReading? {
		KeyRecordReading(
			of: aliceDID, from: records, comparedWith: pin, isEndorsed: isEndorsed)
	}

	private func read(
		_ record: VerifiedRecord<CurrentKeyRecord>, pin: Pin? = nil,
		isEndorsed: (SuccessionHop) -> Bool = { _ in true }
	) -> KeyRecordReading? {
		read([record], pin: pin, isEndorsed: isEndorsed)
	}

	/// Returns a pin, last moved at `revision`, with state that belongs to its lineage only.
	private func fullPin(at revision: String) throws -> Pin {
		let chain = try chain(nil, nil)
		let first = read(
			try published(chain[0], counter: 8, versions: [1, 3], at: self.revision(1)))
		let second = try published(
			chain[1], through: hops(chain), counter: 9, versions: [1, 3], at: revision)
		var pin = try #require(read(second, pin: first?.accepted)?.accepted)
		#expect(pin.continuousPredecessors == [chain[0].descriptor.reference])
		pin.keyPackageRecord = .init(counter: 9, cid: "package")
		return pin
	}

	@Test(
		"At first contact a valid record is accepted, and its key, counter, CID, version and rev are pinned"
	)
	func acceptsFirstContact() throws {
		let chain = try chain(nil, nil)
		let record = try published(
			chain[1], through: hops(chain), counter: 7, versions: [1, 3], cid: "a",
			at: revision(5))
		let pin = Pin(
			descriptor: chain[1].descriptor, continuousPredecessors: [],
			keyRecord: .init(counter: 7, cid: "a"), keyPackageRecord: nil,
			formatVersion: 3, revision: revision(5), supersededLineages: [],
			hasSeenPostQuantumKey: true)
		#expect(read(record) == .accepted(pin))
		#expect(
			KeyRecordReading(of: aliceDID, from: [], comparedWith: nil) { _ in true }
				== nil)
	}

	@Test(
		"A record of another repository, DID, claim or path, or without a good signature, is unusable"
	)
	func rejectsRecordsNotOfTheDID() throws {
		let alice = try chain(nil)[0]
		let bob = try Identity(seed: Data(repeating: 1, count: 32), claim: .atproto(bobDID))
		let pin = try #require(
			read(published(alice, counter: 1, at: revision(1)))?.accepted)
		let good = try published(alice, counter: 2, at: revision(2))
		let unusable = [
			"repository": try published(
				alice, counter: 2, in: bobDID, at: revision(2)),
			"DID": try published(alice, counter: 2, did: bobDID, at: revision(2)),
			"claim": try published(bob, counter: 2, at: revision(2)),
			"collection": try published(
				alice, counter: 2, path: .keyPackage(.suite1), at: revision(2)),
			"record key": try published(
				alice, counter: 2, path: .currentKey(.suite0), at: revision(2)),
			"signature": VerifiedRecord(
				good.record.with(counter: 3), in: aliceDID, at: good.path,
				cid: good.cid, revision: good.revision),
		]
		for pin in [nil, pin] {
			#expect(read(good, pin: pin)?.accepted != nil)
			for (fault, record) in unusable {
				#expect(read(record, pin: pin) == nil, "\(fault)")
			}
		}
	}

	@Test("A record of a suite-0 key is unusable, also over a post-quantum pin")
	func rejectsSuiteDowngrade() throws {
		let postQuantum = try chain(nil)[0]
		let pin = try #require(read(published(postQuantum, at: revision(1)))?.accepted)
		let record = VerifiedRecord(
			try CurrentKeyRecord.suite0(
				seed: Data(repeating: 1, count: 32), counter: 2),
			in: aliceDID, at: .currentKey(.suite0), cid: "record 2",
			revision: revision(2))
		let control = try published(postQuantum, counter: 2, at: revision(2))
		for pin in [nil, pin] {
			#expect(read(record, pin: pin) == nil)
			#expect(read(control, pin: pin)?.accepted != nil)
		}
	}

	@Test("A malformed hop, or one that does not lead to the next, makes the record unusable")
	func rejectsBrokenChains() throws {
		let chain = try chain(nil, nil, nil, nil)
		let good = try hops(chain).map(CurrentKeyRecord.Hop.init)
		let astray = try CurrentKeyRecord.Hop(chain[2].hop(to: chain[2].successor(seed: 9)))
		let broken: [String: [CurrentKeyRecord.Hop]] = [
			"malformed descriptor": [
				.init(from: good[0].from + [0], proof: good[0].proof), good[1],
				good[2],
			],
			"malformed proof": [
				.init(from: good[0].from, proof: good[0].proof + [0]), good[1],
				good[2],
			],
			"gap": [good[0], good[2]],
			"no last hop": [good[0], good[1]],
			"other last hop": [good[0], good[1], astray],
		]

		let pins = [
			nil,
			try #require(read(published(chain[0], at: revision(1)))?.accepted),
			try #require(read(published(chain[3], at: revision(1)))?.accepted),
		]
		for pin in pins {
			let control = try published(
				chain[3], through: good, counter: 2, at: revision(2))
			#expect(read(control, pin: pin)?.accepted != nil)
			for (fault, hops) in broken {
				let record = try published(
					chain[3], through: hops, counter: 2, at: revision(2))
				#expect(read(record, pin: pin) == nil, "\(fault)")
			}
		}
	}

	@Test("At first contact the hops are not verified, so an invalid one does no harm")
	func ignoresInvalidHopsAtFirstContact() throws {
		let chain = try chain(nil, nil)
		let record = try published(
			chain[1], through: [invalid(try chain[0].hop(to: chain[1]))], counter: 2,
			at: revision(2))
		let pin = try #require(read(record)?.accepted)
		#expect(pin.descriptor == chain[1].descriptor)
		#expect(pin.continuousPredecessors.isEmpty)

		let earlier = try #require(read(published(chain[0], at: revision(1)))?.accepted)
		#expect(read(record, pin: earlier)?.discontinuous != nil)
	}

	@Test(
		"A later record of the same key moves the pin, but an older commit does not lower its rev"
	)
	func followsTheSameKey() throws {
		let alice = try chain(nil)[0]
		var pin = try #require(
			read(published(alice, counter: 3, cid: "a", at: revision(5)))?.accepted)
		pin.keyPackageRecord = .init(counter: 2, cid: "package")

		func expectPin(counter: UInt64, cid: String, revision: String) {
			#expect(pin.descriptor == alice.descriptor)
			#expect(pin.keyRecord == .init(counter: counter, cid: cid))
			#expect(pin.revision == revision)
			#expect(pin.keyPackageRecord == .init(counter: 2, cid: "package"))
			#expect(pin.continuousPredecessors.isEmpty)
			#expect(pin.supersededLineages.isEmpty)
		}
		let later = try published(alice, counter: 4, cid: "b", at: revision(8))
		pin = try #require(read(later, pin: pin)?.accepted)
		expectPin(counter: 4, cid: "b", revision: revision(8))

		let olderCommit = try published(alice, counter: 5, cid: "c", at: revision(6))
		pin = try #require(read(olderCommit, pin: pin)?.accepted)
		expectPin(counter: 5, cid: "c", revision: revision(8))

		let sameRecord = try published(alice, counter: 5, cid: "c", at: revision(9))
		pin = try #require(read(sameRecord, pin: pin)?.accepted)
		expectPin(counter: 5, cid: "c", revision: revision(9))
	}

	@Test(
		"A lower counter, or an equal one on another record, is refused in the pinned lineage"
	)
	func rejectsReplayedCounters() throws {
		let chain = try chain(nil, nil)
		let pin = try #require(
			read(published(chain[0], counter: 5, cid: "a", at: revision(1)))?.accepted)
		for (identity, hops) in [(chain[0], []), (chain[1], try hops(chain))] {
			func reading(counter: UInt64, cid: String) throws -> KeyRecordReading? {
				read(
					try published(
						identity, through: hops, counter: counter, cid: cid,
						at: revision(2)),
					pin: pin)
			}
			#expect(try reading(counter: 4, cid: "b") == nil)
			#expect(try reading(counter: 5, cid: "b") == nil)
			#expect(try reading(counter: 6, cid: "b")?.accepted != nil)
		}
		let same = try published(chain[0], counter: 5, cid: "a", at: revision(2))
		#expect(read(same, pin: pin)?.accepted != nil)
	}

	@Test(
		"A later record can raise the pinned format version, and a lower one is then refused"
	)
	func rejectsVersionDowngrade() throws {
		let chain = try chain(nil, nil)
		let first = try #require(read(published(chain[0], at: revision(1)))?.accepted)
		#expect(first.formatVersion == 1)
		let raised = try published(chain[0], counter: 2, versions: [1, 3], at: revision(2))
		let pin = try #require(read(raised, pin: first)?.accepted)
		#expect(pin.formatVersion == 3)

		for (identity, hops) in [(chain[0], []), (chain[1], try hops(chain))] {
			func reading(versions: [UInt16]) throws -> KeyRecordReading? {
				read(
					try published(
						identity, through: hops, counter: 3,
						versions: versions,
						at: revision(3)),
					pin: pin)
			}
			#expect(try reading(versions: [1]) == nil)
			#expect(try reading(versions: [1, 2]) == nil)
			#expect(try reading(versions: [1, 3])?.accepted?.formatVersion == 3)
			#expect(try reading(versions: [1, 4])?.accepted?.formatVersion == 4)
		}
	}

	@Test("An equal or lower depth in the pinned lineage is a rollback, whatever its counter")
	func rejectsRollback() throws {
		let chain = try chain(nil, nil, nil, nil)
		let hops = try hops(chain)
		let pin = try #require(
			read(published(chain[2], counter: 5, at: revision(1)))?.accepted)
		let fork = try chain[1].successor(seed: 9)
		for (identity, hops) in [
			(chain[0], []), (chain[1], [hops[0]]), (fork, [try chain[1].hop(to: fork)]),
		] {
			let record = try published(
				identity, through: hops, counter: 6, at: revision(2))
			#expect(read(record)?.accepted != nil)
			#expect(read(record, pin: pin) == nil)
		}
		let next = try published(chain[3], through: hops, counter: 6, at: revision(2))
		#expect(read(next, pin: pin)?.accepted != nil)
	}

	@Test("Valid, endorsed hops from the pinned key keep the change continuous, however many")
	func acceptsSuccessors() throws {
		for authority in [nil, bobDID] {
			let chain = try chain(authority, authority, authority, authority)
			let pin = try #require(
				read(published(chain[0], at: revision(1)))?.accepted)
			for last in 1...3 {
				let hops = try hops(Array(chain[...last]))
				let record = try published(
					chain[last], through: hops, counter: 2, at: revision(2))
				var asked: [SuccessionHop] = []
				let next = read(record, pin: pin) {
					asked.append($0)
					return true
				}?.accepted
				#expect(asked == (authority == nil ? [] : hops))
				#expect(next?.descriptor == chain[last].descriptor)
				#expect(
					next?.continuousPredecessors
						== Set(chain[..<last].map(\.descriptor.reference)))
				#expect(next?.keyRecord?.counter == 2)
				#expect(next?.revision == revision(2))
				#expect(next?.supersededLineages == [])
			}
		}
	}

	@Test(
		"Keys followed from the pin on stay predecessors after their hops are trimmed, and no key before it is one"
	)
	func remembersPredecessors() throws {
		let chain = try chain(nil, nil, nil, nil)
		let hops = try hops(chain)
		let references = chain.map(\.descriptor.reference)
		let first = try published(chain[1], through: [hops[0]], at: revision(1))
		var pin = try #require(read(first)?.accepted)
		#expect(pin.continuousPredecessors.isEmpty)

		let second = try published(
			chain[2], through: Array(hops[...1]), counter: 2, at: revision(2))
		pin = try #require(read(second, pin: pin)?.accepted)
		#expect(pin.continuousPredecessors == [references[1]])

		let third = try published(
			chain[3], through: [hops[2]], counter: 3, at: revision(3))
		pin = try #require(read(third, pin: pin)?.accepted)
		#expect(pin.continuousPredecessors == [references[1], references[2]])

		let trimmed = try published(chain[3], counter: 4, at: revision(4))
		pin = try #require(read(trimmed, pin: pin)?.accepted)
		#expect(pin.continuousPredecessors == [references[1], references[2]])

		// The pinned key can be there twice, with an unverified detour between.
		let detour = try chain[1].successor(seed: 9)
		let twice = try published(
			chain[2],
			through: [chain[1].hop(to: detour), detour.hop(to: chain[1]), hops[1]],
			counter: 2, at: revision(2))
		#expect(
			read(twice, pin: read(first)?.accepted)?.accepted?.continuousPredecessors
				== [references[1]])
	}

	@Test("A missing or invalid hop from the pinned key makes the change discontinuous")
	func reportsBrokenContinuity() throws {
		let chain = try chain(nil, nil, nil)
		let hops = try hops(chain)
		let pin = try #require(read(published(chain[0], at: revision(1)))?.accepted)
		func reading(through hops: [SuccessionHop]) throws -> KeyRecordReading? {
			read(
				try published(
					chain[2], through: hops, counter: 2, at: revision(2)),
				pin: pin)
		}
		#expect(try reading(through: hops)?.accepted != nil)
		for hops in [
			[], [hops[1]], [invalid(hops[0]), hops[1]], [hops[0], invalid(hops[1])],
		] {
			#expect(
				try reading(through: hops)?.discontinuous?.descriptor
					== chain[2].descriptor)
		}
	}

	@Test(
		"A discontinuous change within the lineage keeps its counters, supersedes nothing and forgets the predecessors"
	)
	func keepsLineageStateOnDiscontinuity() throws {
		let chain = try chain(nil, nil, nil, nil)
		let other = try otherLineage(8)
		var pin = read(try published(other, at: revision(1)))?.accepted
		pin = read(try published(chain[0], at: revision(2)), pin: pin)?.discontinuous
		let second = try published(
			chain[1], through: [chain[0].hop(to: chain[1])], counter: 2,
			versions: [1, 2], at: revision(6))
		pin = read(second, pin: pin)?.accepted
		#expect(pin?.continuousPredecessors.count == 1)
		pin?.keyPackageRecord = .init(counter: 9, cid: "package")

		let last = try published(
			chain[3], counter: 3, versions: [1, 2], cid: "a", at: revision(5))
		let expected = Pin(
			descriptor: chain[3].descriptor, continuousPredecessors: [],
			keyRecord: .init(counter: 3, cid: "a"),
			keyPackageRecord: .init(counter: 9, cid: "package"), formatVersion: 2,
			revision: revision(6), supersededLineages: [other.descriptor.lineageID],
			hasSeenPostQuantumKey: true)
		#expect(read(last, pin: pin) == .discontinuous(expected))
	}

	@Test("An unendorsed hop holds the change, and the pin stays")
	func holdsUnendorsedSuccessors() throws {
		let chain = try chain(nil, bobDID, nil, bobDID, nil)
		let hops = try hops(chain)
		let other = try otherLineage(9)
		let linked = try published(
			chain[1], through: [hops[0]], counter: 2, versions: [1, 2], at: revision(3))
		var earlier = read(try published(other, at: revision(1)))?.accepted
		earlier =
			read(try published(chain[0], at: revision(2)), pin: earlier)?
			.discontinuous
		var pin = try #require(read(linked, pin: earlier)?.accepted)
		pin.keyPackageRecord = .init(counter: 9, cid: "package")
		#expect(pin.continuousPredecessors == [chain[0].descriptor.reference])
		#expect(pin.supersededLineages == [other.descriptor.lineageID])

		let record = try published(
			chain[4], through: hops, counter: 3, versions: [1, 3], cid: "a",
			at: revision(4))
		let accepting = Pin(
			descriptor: chain[4].descriptor, continuousPredecessors: [],
			keyRecord: .init(counter: 3, cid: "a"),
			keyPackageRecord: .init(counter: 9, cid: "package"), formatVersion: 3,
			revision: revision(4), supersededLineages: [other.descriptor.lineageID],
			hasSeenPostQuantumKey: true)
		#expect(
			read(record, pin: pin) { _ in false }
				== .unendorsed(
					[hops[1], hops[3]], holding: pin, accepting: accepting))
		#expect(
			read(record, pin: pin) { $0 == hops[1] }
				== .unendorsed([hops[3]], holding: pin, accepting: accepting))
	}

	@Test(
		"A held change is accepted once endorsed, and has no predecessors if the reader stops waiting"
	)
	func releasesHeldSuccessors() throws {
		let chain = try chain(bobDID, nil)
		let pin = try #require(read(published(chain[0], at: revision(1)))?.accepted)
		let record = try published(
			chain[1], through: hops(chain), counter: 2, at: revision(2))
		guard
			case .unendorsed(_, let holding, let accepting) = read(
				record, pin: pin, isEndorsed: { _ in false })
		else {
			Issue.record("Not held")
			return
		}

		let released = try #require(read(record, pin: holding)?.accepted)
		#expect(released.descriptor == chain[1].descriptor)
		#expect(released.continuousPredecessors == [chain[0].descriptor.reference])

		// The late endorsement no longer matters to a reader that has moved on.
		#expect(read(record, pin: accepting) == .accepted(accepting))
		#expect(accepting.continuousPredecessors.isEmpty)
	}

	@Test("A change within the lineage passes under a far-future rev, which stays pinned")
	func ignoresRevisionWithinTheLineage() throws {
		let chain = try chain(nil, nil, nil)
		let hops = try hops(chain)
		let farFuture = "jzzzzzzzzzzzz"
		let pin = try #require(read(published(chain[0], at: farFuture))?.accepted)
		let successor = try published(
			chain[1], through: [hops[0]], counter: 2, at: revision(2))
		let unlinked = try published(chain[2], counter: 2, at: revision(2))
		let next = try #require(read(successor, pin: pin)?.accepted)
		#expect(next.descriptor == chain[1].descriptor)
		#expect(next.revision == farFuture)
		#expect(read(unlinked, pin: pin)?.discontinuous?.revision == farFuture)
	}

	@Test(
		"A new lineage at a later rev is discontinuous, and starts with its own counters and version and no predecessors"
	)
	func followsNewLineage() throws {
		let pin = try fullPin(at: revision(2))
		let (second, third) = (try otherLineage(8), try otherLineage(9))
		let expected = Pin(
			descriptor: second.descriptor, continuousPredecessors: [],
			keyRecord: .init(counter: 1, cid: "a"), keyPackageRecord: nil,
			formatVersion: 1, revision: revision(3),
			supersededLineages: [pin.descriptor.lineageID],
			hasSeenPostQuantumKey: true)
		let next = try published(second, counter: 1, cid: "a", at: revision(3))
		#expect(read(next, pin: pin) == .discontinuous(expected))
		#expect(
			read(try published(third, at: revision(4)), pin: expected)?
				.discontinuous?.supersededLineages
				== [pin.descriptor.lineageID, second.descriptor.lineageID])
	}

	@Test(
		"A new lineage at an equal or earlier rev is stale, and accepting it lowers the pinned rev"
	)
	func reportsStaleLineage() throws {
		let pin = try fullPin(at: revision(5))
		let other = try otherLineage(8)
		let later = try published(other, at: revision(6))
		#expect(read(later, pin: pin)?.discontinuous != nil)

		for number in [5, 3] {
			let record = try published(other, cid: "a", at: revision(number))
			let accepting = Pin(
				descriptor: other.descriptor, continuousPredecessors: [],
				keyRecord: .init(counter: 1, cid: "a"), keyPackageRecord: nil,
				formatVersion: 1, revision: revision(number),
				supersededLineages: [pin.descriptor.lineageID],
				hasSeenPostQuantumKey: true)
			#expect(read(record, pin: pin) == .stale(accepting: accepting))
			#expect(read(record, pin: accepting) == .accepted(accepting))
		}
	}

	@Test("A superseded lineage is refused at any rev, also after a stale one was accepted")
	func rejectsSupersededLineages() throws {
		let chain = try chain(nil, nil)
		let (second, third) = (try otherLineage(7), try otherLineage(8))
		let first = read(try published(chain[0], at: revision(4)))?.accepted
		let pin = read(try published(second, at: revision(5)), pin: first)?.discontinuous
		let stale = read(try published(third, at: revision(2)), pin: pin)?.stale
		#expect(stale?.descriptor == third.descriptor)

		for number in [1, 9] {
			let known = try published(chain[0], counter: 9, at: revision(number))
			let successor = try published(
				chain[1], through: hops(chain), counter: 9, at: revision(number))
			for pin in [pin, stale] {
				#expect(read(known, pin: pin) == nil)
				#expect(read(successor, pin: pin) == nil)
			}
			let replaced = try published(second, counter: 9, at: revision(number))
			#expect(read(replaced, pin: pin)?.accepted != nil)
			#expect(read(replaced, pin: stale) == nil)
		}
		let new = try published(otherLineage(9), at: revision(9))
		#expect(read(new, pin: pin)?.discontinuous != nil)
		#expect(read(new, pin: stale)?.discontinuous != nil)
	}

	@Test(
		"The hop from a pinned classical key makes the change to the first post-quantum key continuous"
	)
	func followsClassicalKey() throws {
		let classical = try Identity(seed: Data(repeating: 1, count: 32), suite: .suite0)
		let first = try classical.successor(seed: 2)
		let hop = try classical.hop(to: first)
		let pin = Pin(classical: classical.descriptor, replacing: nil)
		#expect(pin != nil)

		let expected = Pin(
			descriptor: first.descriptor,
			continuousPredecessors: [classical.descriptor.reference],
			keyRecord: .init(counter: 1, cid: "a"), keyPackageRecord: nil,
			formatVersion: 1, revision: revision(1), supersededLineages: [],
			hasSeenPostQuantumKey: true)
		let linked = try published(first, through: [hop], cid: "a", at: revision(1))
		#expect(read(linked, pin: pin) == .accepted(expected))
		for hops in [[], [invalid(hop)]] {
			let record = try published(first, through: hops, at: revision(1))
			#expect(read(record, pin: pin)?.discontinuous?.supersededLineages == [])
		}
	}

	@Test("A classical pin has no rev, so no new lineage is stale to it")
	func acceptsAnyRevisionOverClassicalPin() throws {
		let classical = try Identity(seed: Data(repeating: 1, count: 32), suite: .suite0)
		let record = try published(otherLineage(8), at: "2222222222222")
		let pin = Pin(classical: classical.descriptor, replacing: nil)
		#expect(pin != nil)
		let next = try #require(read(record, pin: pin)?.discontinuous)
		#expect(next.revision == "2222222222222")
		#expect(next.supersededLineages == [classical.descriptor.lineageID])

		let postQuantum = read(try published(chain(nil)[0], at: "2222222222222"))?.accepted
		#expect(read(record, pin: postQuantum)?.stale != nil)
	}

	@Test("A change held from a classical key already rules out the classical key")
	func remembersHeldPostQuantumKey() throws {
		// A classical key names no authority, so only a later hop can lack an endorsement.
		let classical = try Identity(seed: Data(repeating: 1, count: 32), suite: .suite0)
		let first = try classical.successor(seed: 2, authority: bobDID)
		let second = try first.successor(seed: 3)
		let hops = [try classical.hop(to: first), try first.hop(to: second)]
		let pin = try #require(Pin(classical: classical.descriptor, replacing: nil))
		let record = try published(second, through: hops, at: revision(1))
		guard
			case .unendorsed([hops[1]], let holding, _) = read(
				record, pin: pin, isEndorsed: { _ in false })
		else {
			Issue.record("Not held")
			return
		}
		let expected = Pin(
			descriptor: classical.descriptor, continuousPredecessors: [],
			keyRecord: nil,
			keyPackageRecord: nil, formatVersion: 0, revision: nil,
			supersededLineages: [], hasSeenPostQuantumKey: true)
		#expect(!pin.hasSeenPostQuantumKey)
		#expect(holding == expected)
		#expect(Pin(classical: classical.descriptor, replacing: holding) == nil)
	}

	@Test("A pin of another DID makes no record usable")
	func rejectsPinOfAnotherDID() throws {
		let bob = try Identity(seed: Data(repeating: 9, count: 32), claim: .atproto(bobDID))
		let bobs = try published(bob, did: bobDID, in: bobDID, at: revision(1))
		let reading = KeyRecordReading(of: bobDID, from: [bobs], comparedWith: nil) { _ in
			true
		}
		let pin = try #require(reading?.accepted)
		let record = try published(chain(nil)[0], at: revision(2))
		#expect(read(record)?.accepted != nil)
		#expect(read(record, pin: pin) == nil)
	}

	@Test("Of one lineage the highest counter is read, in any order and at any rev")
	func takesHighestCounter() throws {
		let chain = try chain(nil, nil, nil)
		let hops = try hops(chain)
		let pin = try #require(read(published(chain[0], at: revision(1)))?.accepted)
		let records = [
			try published(chain[0], counter: 2, at: revision(9)),
			try published(chain[2], through: hops, counter: 4, at: revision(3)),
			try published(chain[1], through: [hops[0]], counter: 3, at: revision(6)),
		]
		for pin in [nil, pin] {
			for records in orders(of: records) {
				let next = read(records, pin: pin)?.accepted
				#expect(next?.descriptor == chain[2].descriptor)
				#expect(next?.keyRecord?.counter == 4)
			}
		}
	}

	@Test("Of two records with one counter in a lineage, the one at the later rev is read")
	func takesLatestRevisionOfOneCounter() throws {
		let alice = try chain(nil)[0]
		let records = [
			try published(alice, counter: 2, cid: "b", at: revision(4)),
			try published(alice, counter: 2, cid: "a", at: revision(6)),
		]
		for records in orders(of: records) {
			let pin = read(records)?.accepted
			#expect(pin?.keyRecord == .init(counter: 2, cid: "a"))
			#expect(pin?.revision == revision(6))
		}
	}

	@Test("Between lineages the later rev is read, in any order and with any counters")
	func takesLatestRevisionBetweenLineages() throws {
		let (alice, other) = (try chain(nil)[0], try otherLineage(8))
		let pin = try #require(read(published(alice, at: revision(1)))?.accepted)
		let known = try published(alice, counter: 9, cid: "b", at: revision(4))
		for records in orders(of: [
			known, try published(other, counter: 1, cid: "a", at: revision(6)),
		]) {
			#expect(read(records)?.accepted?.descriptor == other.descriptor)
			#expect(
				read(records, pin: pin)?.discontinuous?.descriptor
					== other.descriptor)
		}
		for records in orders(of: [
			known, try published(other, counter: 99, cid: "c", at: revision(3)),
		]) {
			#expect(read(records)?.accepted?.descriptor == alice.descriptor)
			#expect(read(records, pin: pin)?.accepted?.descriptor == alice.descriptor)
		}
	}

	@Test("An old record in a late commit does not speak for its lineage")
	func comparesLineagesByTheirNewestRecords() throws {
		let (alice, other) = (try chain(nil)[0], try otherLineage(8))
		let records = [
			try published(alice, counter: 6, at: revision(8)),
			try published(alice, counter: 5, at: revision(10)),
			try published(other, at: revision(9)),
		]
		for records in orders(of: records) {
			#expect(read(records)?.accepted?.descriptor == other.descriptor)
		}
	}

	@Test(
		"A record from several commits is pinned at the latest, and a full tie does not depend on the order"
	)
	func takesLatestCommitOfOneRecord() throws {
		let alice = try chain(nil)[0]
		let commits = [
			try published(alice, cid: "a", at: revision(4)),
			try published(alice, cid: "a", at: revision(6)),
		]
		for records in orders(of: commits) {
			#expect(read(records)?.accepted?.revision == revision(6))
		}

		// Several lineages, since an order that ignores the CID can still be right by chance.
		let others = try (8...17).map { try otherLineage($0) }
		for identity in [alice] + others {
			let tied = [
				try published(alice, cid: "a", at: revision(4)),
				try published(identity, cid: "b", at: revision(4)),
			]
			for records in orders(of: tied) {
				let pin = read(records)?.accepted
				#expect(pin?.descriptor == identity.descriptor)
				#expect(pin?.keyRecord?.cid == "b")
			}
		}
	}

	@Test(
		"A refused record, whatever its counter and rev, does not hide another"
	)
	func skipsRefusedRecords() throws {
		let chain = try chain(nil, nil)
		let superseded = try otherLineage(8)
		let first = read(try published(superseded, at: revision(1)))?.accepted
		let current = try published(
			chain[1], counter: 5, versions: [1, 2], cid: "a", at: revision(2))
		let pin = try #require(read(current, pin: first)?.discontinuous)

		let unsigned = try published(
			chain[1], counter: 9, versions: [1, 2], at: revision(9))
		let refused = [
			"superseded": try published(superseded, counter: 9, at: revision(9)),
			"older version": try published(chain[1], counter: 9, at: revision(9)),
			"rollback": try published(
				chain[0], counter: 9, versions: [1, 2], at: revision(9)),
			"conflict": try published(
				chain[1], counter: 5, versions: [1, 2], cid: "b", at: revision(9)),
			"signature": VerifiedRecord(
				unsigned.record.with(counter: 10), in: aliceDID, at: unsigned.path,
				cid: unsigned.cid, revision: unsigned.revision),
		]
		let expected = read(current, pin: pin)
		#expect(expected?.accepted != nil)
		for (fault, record) in refused {
			#expect(read(record, pin: pin) == nil, "\(fault)")
			for records in orders(of: [current, record]) {
				#expect(read(records, pin: pin) == expected, "\(fault)")
			}
		}
		#expect(read(refused.values + [current], pin: pin) == expected)
	}

	@Test(
		"A stale lineage later than every other record is reported, and an earlier one is passed over"
	)
	func comparesStaleLineagesByRevision() throws {
		let chain = try chain(nil, nil)
		let other = try otherLineage(8)
		let pin = try #require(read(published(chain[0], at: revision(9)))?.accepted)
		let stale = try published(other, at: revision(5))
		func successor(at number: Int) throws -> VerifiedRecord<CurrentKeyRecord> {
			try published(
				chain[1], through: hops(chain), counter: 2, at: revision(number))
		}
		for records in orders(of: [stale, try successor(at: 4)]) {
			#expect(read(records, pin: pin)?.stale?.descriptor == other.descriptor)
		}
		for records in orders(of: [stale, try successor(at: 6)]) {
			#expect(
				read(records, pin: pin)?.accepted?.descriptor == chain[1].descriptor
			)
		}
	}

	@Test("A held successor is not dropped for an older record of the pinned key")
	func holdsDespiteOlderRecords() throws {
		let chain = try chain(bobDID, nil)
		let hops = try hops(chain)
		let pin = try #require(read(published(chain[0], at: revision(1)))?.accepted)
		let successor = try published(
			chain[1], through: hops, counter: 3, at: revision(5))
		let older = try published(chain[0], counter: 2, at: revision(6))
		let expected = read(successor, pin: pin) { _ in false }
		guard case .unendorsed(hops, holding: pin, _) = expected else {
			Issue.record("Not held")
			return
		}
		for records in orders(of: [successor, older]) {
			#expect(read(records, pin: pin) { _ in false } == expected)
		}
	}
}

extension CurrentKeyRecord.Hop {
	fileprivate init(_ hop: SuccessionHop) throws {
		self.init(
			from: try StrictCBOR.encode(hop.predecessor),
			proof: try StrictCBOR.encode(hop.proof))
	}
}

extension KeyRecordReading {
	fileprivate var accepted: Pin? {
		if case .accepted(let pin) = self { pin } else { nil }
	}

	fileprivate var discontinuous: Pin? {
		if case .discontinuous(let pin) = self { pin } else { nil }
	}

	fileprivate var stale: Pin? {
		if case .stale(let pin) = self { pin } else { nil }
	}
}
