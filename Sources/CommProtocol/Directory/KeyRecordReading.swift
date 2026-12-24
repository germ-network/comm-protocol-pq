/// What a DID's key record says of its identity key, compared with the reader's pin.
///
/// Each case carries the pin to store. If the stored pin is no longer the one that this reading was
/// compared with, store nothing and read again. A reader that gets none has "no usable binding": it
/// keeps its pin, starts no session with the DID, and shows existing ones as unverified (spec
/// section 6.2).
///
/// Get one only by reading: a case made from a stored pin doesn't tell that its key is held.
public enum KeyRecordReading: Hashable, Sendable {
	/// The key is the pinned one or its continuous successor, or the first that the reader sees.
	case accepted(Pin)
	/// The key replaces the pinned one with no proof that the same user holds it. New
	/// sessions replace those with the old key, and the user is told.
	case discontinuous(Pin)
	/// The key succeeds the pinned one, but the authorities have not endorsed these successions.
	///
	/// Store `holding`, which stays at the earlier key, and read again with the record that each
	/// hop's `predecessor.authority` keeps for the DID at `RecordPath.authority(for:)`. After
	/// a short wait of the application's choosing, store `accepting` instead, and treat the change
	/// as discontinuous. If `holding` is no longer the stored pin by then, read again instead.
	case unendorsed([SuccessionHop], holding: Pin, accepting: Pin)
	/// The key is of a new lineage, but its record is no later than one already accepted, so it is
	/// probably an old one.
	///
	/// There is no usable binding unless the application, having shown that the record looks stale,
	/// accepts it: then it stores `accepting`, and treats the change as discontinuous. If the
	/// stored pin has changed since this reading, it reads again instead.
	case stale(accepting: Pin)
}

extension KeyRecordReading {
	/// Reads the key record of `did` by spec section 6.2, or returns `nil` if none of `records` is
	/// usable: each is invalid, of a superseded lineage, or in the pinned lineage a replay, a
	/// downgrade or a rollback, or `pin` is of another DID.
	///
	/// Read first with no endorsements. Only if the result is `unendorsed` are any needed.
	///
	/// - Parameters:
	///   - records: The key records that the reader's key monitors gave, in any order. Read them
	///     together: one at a time, the result would depend on the order.
	///   - pin: The pin from the last reading, or `nil` at first contact.
	///   - authorityRecords: The records in which key change authorities endorse successions of
	///     `did`, in any order. One that lists a succession endorses it, whatever another says.
	public init?(
		of did: DID, from records: [VerifiedRecord<CurrentKeyRecord>],
		comparedWith pin: Pin?,
		endorsedBy authorityRecords: [VerifiedRecord<AuthorityRecord>] = []
	) {
		let path = RecordPath.authority(for: did)
		self.init(of: did, from: records, comparedWith: pin) { hop in
			guard let proofHash = try? hop.proof.proofHash else { return false }
			return authorityRecords.contains {
				$0.repository == hop.predecessor.authority && $0.path == path
					&& $0.record.did == did
					&& $0.record.proofs.contains(proofHash)
			}
		}
	}

	/// Reads the key record of `did` by spec section 6.2, or returns `nil` if none of `records` is
	/// usable: each is invalid, of a superseded lineage, or in the pinned lineage a replay, a
	/// downgrade or a rollback, or `pin` is of another DID.
	///
	/// Of several others it takes the one with the highest counter in each lineage, and of those
	/// the one from the latest commit, even if that is stale.
	///
	/// Only one suite's records are ever valid. Once there are two, this has to take the highest
	/// suite first, and refuse one below the pin's.
	///
	/// - Parameters:
	///   - records: The key records that the reader's key monitors gave, in any order. Read them
	///     together: one at a time, the result would depend on the order.
	///   - pin: The pin from the last reading, or `nil` at first contact.
	///   - isEndorsed: Returns whether the authority that the hop's `predecessor` names has
	///     published the hop's `proofHash` for the DID. Called only for a valid hop from the pinned
	///     key on, whose predecessor names an authority.
	init?(
		of did: DID, from records: [VerifiedRecord<CurrentKeyRecord>],
		comparedWith pin: Pin?,
		isEndorsed: (SuccessionHop) -> Bool
	) {
		let usable = records.compactMap { ValidKeyRecord($0, of: did) }
			.filter { pin.map($0.isAcceptable) ?? true }
		// Ranked all at once by these two orders, three records could each lose to another.
		let newest = Dictionary(grouping: usable, by: \.descriptor.lineageID).values
			.compactMap { $0.max { $0.orderInLineage < $1.orderInLineage } }
		guard let record = newest.max(by: { $0.orderAmongLineages < $1.orderAmongLineages })
		else { return nil }
		let unlinked = record.pin(replacing: pin, predecessors: [])
		guard let pin else {
			self = .accepted(unlinked)
			return
		}
		guard record.isOfLineage(of: pin) else {
			let isLater = pin.revision.map { record.revision > $0 } ?? true
			self = isLater ? .discontinuous(unlinked) : .stale(accepting: unlinked)
			return
		}
		var predecessors = pin.continuousPredecessors
		guard record.descriptor != pin.descriptor else {
			self = .accepted(record.pin(replacing: pin, predecessors: predecessors))
			return
		}

		switch Continuity.classify(
			from: pin.descriptor, to: record.descriptor, through: record.hops,
			isEndorsed: isEndorsed)
		{
		case .continuous:
			// The hops before the pinned key are not verified.
			let followed =
				record.hops.map(\.predecessor).reversed()
				.prefix { $0 != pin.descriptor } + [pin.descriptor]
			predecessors.formUnion(followed.map(\.reference))
			self = .accepted(record.pin(replacing: pin, predecessors: predecessors))
		case .unendorsed(let hops):
			var holding = pin
			holding.hasSeenPostQuantumKey = true
			self = .unendorsed(hops, holding: holding, accepting: unlinked)
		case .discontinuous:
			self = .discontinuous(unlinked)
		}
	}
}

/// A key record that is valid for the DID it was read for, whatever the reader's pin.
private struct ValidKeyRecord {
	let descriptor: IdentityDescriptor
	/// Each names the next as its successor, or `descriptor` for the last. Their signatures are
	/// not verified.
	let hops: [SuccessionHop]
	let counterAndCID: Pin.AcceptedRecord
	let formatVersion: UInt16
	let revision: String

	init?(_ verified: VerifiedRecord<CurrentKeyRecord>, of did: DID) {
		let record = verified.record
		guard verified.repository == did, record.did == did,
			let descriptor = record.signedDescriptor(),
			verified.path == .currentKey(descriptor.key.suite),
			descriptor.claim == .atproto(did),
			let formatVersion = record.signatures.keys.max(),
			let hops = try? record.hops
		else { return nil }
		let successors = hops.dropFirst().map(\.predecessor) + [descriptor]
		guard zip(hops, successors).allSatisfy({ $0.proof.to == $1.reference }) else {
			return nil
		}
		self.descriptor = descriptor
		self.hops = hops
		counterAndCID = .init(counter: record.counter, cid: verified.cid)
		self.formatVersion = formatVersion
		revision = verified.revision
	}

	/// Orders the records of one lineage. The CID only makes the order total.
	var orderInLineage: (UInt64, String, String) {
		(counterAndCID.counter, revision, counterAndCID.cid)
	}

	/// Orders records of different lineages, whose counters don't compare.
	var orderAmongLineages: (String, String) {
		(revision, counterAndCID.cid)
	}

	func isOfLineage(of pin: Pin) -> Bool {
		descriptor.lineageID == pin.descriptor.lineageID
	}

	/// Returns whether `pin` is of the record's DID, and the record is neither a replay, a
	/// downgrade nor a rollback to it. It can still be stale.
	func isAcceptable(to pin: Pin) -> Bool {
		guard descriptor.claim == pin.descriptor.claim else { return false }
		guard isOfLineage(of: pin) else {
			return !pin.supersededLineages.contains(descriptor.lineageID)
		}
		let isReplay = pin.keyRecord.map {
			counterAndCID.counter <= $0.counter && counterAndCID != $0
		}
		return isReplay != true && formatVersion >= pin.formatVersion
			&& (descriptor == pin.descriptor || descriptor.depth > pin.descriptor.depth)
	}

	/// Returns the pin of a reader that had `pin` and accepts this record.
	func pin(replacing pin: Pin?, predecessors: Set<IdentityDescriptorRef>) -> Pin {
		let ofLineage = pin.flatMap { isOfLineage(of: $0) ? $0 : nil }
		var supersededLineages = pin?.supersededLineages ?? []
		if let pin, ofLineage == nil {
			supersededLineages.append(pin.descriptor.lineageID)
		}
		return Pin(
			descriptor: descriptor, continuousPredecessors: predecessors,
			keyRecord: counterAndCID, keyPackageRecord: ofLineage?.keyPackageRecord,
			formatVersion: formatVersion,
			revision: ofLineage?.revision.map { max($0, revision) } ?? revision,
			supersededLineages: supersededLineages, hasSeenPostQuantumKey: true)
	}
}
