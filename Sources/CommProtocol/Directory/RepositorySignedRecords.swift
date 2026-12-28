import Foundation

/// The record that says who may start a conversation, judged against the Bluesky graph.
///
/// Only the repository signs it. With no such record, the graph admits nobody.
public struct BlueskyPolicyRecord: Hashable, Sendable {
	/// The policy's name, from an open set.
	public let policy: String

	/// Creates a record from the fields of one that was read.
	public init(policy: String) {
		self.policy = policy
	}

	/// The policy that admits the accounts its owner follows.
	public static let follows = Self(policy: "follows")

	/// Returns whether the policy admits an account, given whether the policy's owner follows
	/// it.
	///
	/// An unknown policy admits nobody.
	public func admitsAccount(followedByOwner isFollowed: Bool) -> Bool {
		self == .follows && isFollowed
	}
}

/// The record in which a key change authority endorses the successions of one DID.
///
/// Only the authority's repository signs it.
public struct AuthorityRecord: Hashable, Sendable {
	/// The DID whose successions are endorsed.
	public let did: DID
	/// The proof hashes of the endorsed successions, oldest first.
	public let proofs: [Data]

	/// Creates a record from its fields.
	public init(did: DID, proofs: [Data]) {
		self.did = did
		self.proofs = proofs
	}
}
