/// A fixed set of DIDs that hold one conversation.
///
/// A member's index is its position in `members`. Everyone computes the same one from the DIDs
/// alone, so frames name members by it.
struct Cohort: Hashable, Sendable {
	/// The members in index order: sorted by the bytes of their DIDs.
	let members: [DID]

	/// Creates the cohort of `members`.
	init(_ members: Set<DID>) {
		self.members = members.sorted()
	}

	/// Returns the index of `member`, or `nil` if it is not in the cohort.
	func index(of member: DID) -> UInt64? {
		members.firstIndex(of: member).map(UInt64.init)
	}
}
