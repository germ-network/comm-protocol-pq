/// A succession as a key record carries it: the descriptor it starts from and its proof.
///
/// It leads to the next hop's `predecessor`, or to the current descriptor for the last hop.
/// Nothing about it is verified.
struct SuccessionHop: Hashable, Sendable {
	let predecessor: IdentityDescriptor
	let proof: SuccessionProof
}

/// Whether a reader can follow a DID's change of identity key from the one it knew.
enum Continuity: Hashable, Sendable {
	/// Valid, endorsed successions lead from the one key to the other.
	case continuous
	/// Valid successions lead there, but these are not endorsed, oldest first.
	///
	/// The reader "MAY hold the hop's classification for a short wait" and classify again, "and
	/// then treats the hop as not continuous" (spec section 5.3).
	case unendorsed([SuccessionHop])
	/// No chain of valid successions among the hops leads there, so no endorsement can help.
	case discontinuous

	/// Classifies the change from `pinned` to `current`, two descriptors of one DID.
	///
	/// The caller rules out a change that isn't one first: the same descriptor, or a rollback
	/// to an earlier one, is `discontinuous` here.
	///
	/// - Parameters:
	///   - hops: The successions that lead to `current`, oldest first, from its key record and,
	///     before those, any that a key monitor supplied. Those before `pinned` are ignored.
	///   - isEndorsed: Returns whether the authority that the hop's `predecessor` names has
	///     published the hop's `proofHash` for the DID. Not called for a hop whose predecessor
	///     names none, which needs no endorsement.
	static func classify(
		from pinned: IdentityDescriptor, to current: IdentityDescriptor,
		through hops: [SuccessionHop],
		isEndorsed: (SuccessionHop) throws -> Bool
	) rethrows -> Continuity {
		guard let start = hops.lastIndex(where: { $0.predecessor == pinned }) else {
			return .discontinuous
		}
		let hops = hops[start...]
		let successors = hops.dropFirst().map(\.predecessor) + [current]
		guard
			zip(hops, successors).allSatisfy({ hop, successor in
				hop.proof.isValid(from: hop.predecessor, to: successor)
			})
		else { return .discontinuous }

		let unendorsed = try hops.filter {
			try $0.predecessor.authority != nil && !isEndorsed($0)
		}
		return unendorsed.isEmpty ? .continuous : .unendorsed(unendorsed)
	}
}
