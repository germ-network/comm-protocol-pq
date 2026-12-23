/// What a DID's key record says of its identity key, compared with the reader's pin.
///
/// Each case carries the pin to store. A reader that gets none has "no usable binding": it keeps
/// its pin, starts no session with the DID, and shows existing ones as unverified (spec
/// section 6.2).
enum KeyRecordReading: Hashable, Sendable {
	/// The key is the pinned one or its continuous successor, or the first that the reader sees.
	case accepted(Pin)
	/// The key replaces the pinned one with no proof that the same user holds it. New
	/// sessions replace those with the old key, and the user is told.
	case discontinuous(Pin)
	/// The key succeeds the pinned one, but the authorities have not endorsed these successions.
	///
	/// Store `holding`, which stays at the earlier key, and read again with the endorsements. After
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
	/// usable: each is invalid, below the pin in counter, format version or depth, or of a superseded
	/// lineage.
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
		fatalError("unimplemented")
	}
}
