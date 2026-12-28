/// What a reader keeps about one DID's records in the key directory (spec section 6.2).
///
/// `KeyRecordReading` compares each key record with it and gives the pin to store next. Without
/// the stored pin, the reader can't tell a replayed or replaced key from the current one.
public struct Pin: Codable, Hashable, Sendable {
	/// A record that was accepted, by what tells it from an older or a conflicting one.
	struct AcceptedRecord: Codable, Hashable, Sendable {
		let counter: UInt64
		let cid: String
	}

	/// The DID's current identity key for this reader.
	///
	/// Its suite is the highest accepted for the DID, and its depth the highest in its lineage,
	/// since a reading lowers neither.
	let descriptor: IdentityDescriptor
	/// The earlier keys of the lineage from which the change to `descriptor` is continuous for
	/// this reader.
	///
	/// A seat that presents one still speaks for the DID (spec section 5.3), also after the owner
	/// has trimmed the successions from it.
	let continuousPredecessors: Set<IdentityDescriptorRef>
	/// The key record with the highest counter in the lineage, or `nil` if only the classical key
	/// is known.
	let keyRecord: AcceptedRecord?
	/// The KeyPackage record with the highest counter in the lineage, if one was accepted.
	var keyPackageRecord: AcceptedRecord?
	/// The highest format version of a record in the lineage, also one that this library doesn't
	/// implement, or 0 if none was accepted.
	var formatVersion: UInt16
	/// The latest `rev` of a commit from which a key record was accepted, or `nil` if only the
	/// classical key is known. Accepting a stale lineage lowers it.
	let revision: String?
	/// The lineages that others replaced, oldest first. None of them is accepted again.
	let supersededLineages: [LineageID]
	/// Whether a post-quantum key record was ever valid for the DID, even if its key isn't pinned
	/// yet.
	///
	/// If so, the reader "MUST NOT accept the predecessor protocol, or a classical key on its
	/// own", and ignores the declaration's contact policy (spec section 7.4).
	public internal(set) var hasSeenPostQuantumKey: Bool
}

extension Pin {
	/// Creates the pin of a DID known only by the classical key in its declaration, or returns
	/// `nil` if `descriptor` is not of suite 0, or `pin` has seen a post-quantum key.
	///
	/// - Parameter pin: The stored pin of the DID, if there is one. The new pin keeps nothing of it.
	public init?(classical descriptor: IdentityDescriptor, replacing pin: Pin?) {
		guard descriptor.key.suite == .suite0, pin?.hasSeenPostQuantumKey != true else {
			return nil
		}
		self.init(
			descriptor: descriptor, continuousPredecessors: [], keyRecord: nil,
			keyPackageRecord: nil, formatVersion: 0, revision: nil,
			supersededLineages: [], hasSeenPostQuantumKey: false)
	}
}
