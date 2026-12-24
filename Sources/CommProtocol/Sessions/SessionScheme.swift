import Foundation

/// The mechanics of 1:1 sessions: MLS groups of two, their Welcomes and their messages.
///
/// A scheme checks what MLS and the scheme's own specification require. What this protocol adds,
/// above all who a leaf speaks for, is the caller's to check, on what the scheme returns.
///
/// Nothing here changes stored state: a caller that refuses a result drops it.
public protocol SessionScheme<Group>: KeyPackageValidating {
	/// This member's state of one of the scheme's groups.
	associatedtype Group: SessionGroup

	/// Makes a group with the leaves of two published KeyPackages, and the Welcome to it.
	///
	/// The group's `group_id` commits to a fresh seed and both references. Its
	/// `required_capabilities` list the credential types of the leaves.
	///
	/// - Parameters:
	///   - own: This member's KeyPackage, whose private keys the scheme has.
	///   - peer: The recipient's KeyPackage, to which the Welcome is sealed.
	///   - introduction: What the Welcome carries as its `application_data`.
	func makeGroup(
		from own: CurrentKeyPackage, to peer: CurrentKeyPackage, introduction: Data
	) throws -> (group: Group, welcome: Data)

	/// Opens a Welcome, or returns `nil` if it is sealed to no KeyPackage whose private keys the
	/// scheme has, is malformed, or names a `group_id` that doesn't commit to its two
	/// KeyPackages.
	func inspect(_ welcome: Data) -> InspectedWelcome?

	/// Returns the group that a Welcome admits this member to, or `nil` if there can never be
	/// one, such as when the initiator's leaf in it is not the one in `initiator`.
	///
	/// There is none either if the leaf key in `initiator` didn't sign the Welcome's GroupInfo. The
	/// introduction isn't signed: it is "as strongly the initiator's as any message of the first
	/// epoch (Section 14.10), and no more" (spec section 8.6).
	///
	/// It needs no private key but those in `welcome`.
	///
	/// - Parameter initiator: The record that holds the KeyPackage named by the Welcome.
	func join(_ welcome: InspectedWelcome, from initiator: KeyPackageRecord) -> Group?
}

/// A Welcome that was opened and not accepted yet.
///
/// Store it while it is held. "A Welcome kept for inspection keeps what it needs to be joined"
/// (spec section 6.1.3), after the KeyPackage's private keys are deleted too.
public struct InspectedWelcome: Codable, Hashable, Sendable {
	/// The `group_id`, which the scheme recomputed. It commits to both KeyPackages.
	package let groupID: Data
	/// The initiator's KeyPackage, which the Welcome only names.
	package let initiatorKeyPackage: SlimKeyPackageRef
	/// The encoded `Introduction`.
	package let introduction: Data
	/// What the scheme needs to join, in its own encoding. It holds private keys.
	package let joinState: Data

	/// Creates a Welcome from what a scheme found in it.
	package init(
		groupID: Data, initiatorKeyPackage: SlimKeyPackageRef, introduction: Data,
		joinState: Data
	) {
		self.groupID = groupID
		self.initiatorKeyPackage = initiatorKeyPackage
		self.introduction = introduction
		self.joinState = joinState
	}
}

/// This member's state of one MLS group of two.
///
/// It has its own copy of the private keys of this member's KeyPackage for as long as it needs them,
/// since they are deleted elsewhere: "a 1:1 session keeps its own copy of the leaf's keys until this
/// member's first commit with an UpdatePath" (spec section 6.1.3).
///
/// It is a value, so that a message that turns out to be invalid or has to wait leaves no trace:
/// apply it to a copy, and keep the copy only if the message is taken.
public protocol SessionGroup: Codable, Sendable {
	/// This member's leaf.
	var ownLeaf: SeatView { get }
	/// The other member's leaf.
	var peerLeaf: SeatView { get }

	/// Returns the body of a put that carries the encoded envelope `frame`.
	///
	/// A commit "never causes a send of its own" (spec section 9.1), so this can also make one. If
	/// it moves `ownLeaf`, check that with `Seat.checkCommit` too, and store the new seat with the
	/// group. Store the group before the body is sent, since one message key must not protect two
	/// frames.
	///
	/// If `makeCredential` isn't `nil`, this member has a new descriptor to take up. This call then
	/// makes a commit if it can, which has to move the leaf to a new key, with the credential that
	/// `makeCredential` returns for that key. If it can't, because it isn't this member's turn or an
	/// earlier commit isn't finished, it makes none, and the caller asks again with the next frame.
	/// Whether any other commit moves the leaf is the scheme's choice, but this member's first has to.
	///
	/// `ownLeaf` moves in the call that makes the commit, however many bodies carry its parts. Later
	/// calls change nothing about that commit, whatever they are passed.
	///
	/// - Parameter makeCredential: Returns the encoded `LeafCredential` for a leaf `signature_key`,
	///   of the credential type that `ownLeaf` has. Call it once for a key, and keep the result.
	mutating func protect(
		_ frame: Data,
		certifyingNewLeafKeyWith makeCredential: ((_ leafKey: Data) throws -> Data)?
	) throws -> Data

	/// Opens the body of a put that the other member made.
	///
	/// Throws if it isn't of this group, was opened before, or can't be opened yet.
	///
	/// It opens what the other member sent before it took this member's latest commit: messages
	/// cross commits, and a member that holds a commit goes on sending without it.
	mutating func unprotect(_ body: Data) throws -> UnprotectedBody
}

/// What the body of a put does to a group, and carries.
public struct UnprotectedBody: Hashable, Sendable {
	/// The encoded envelope, or `nil` if the put carries only parts of a commit.
	let frame: Data?
	/// The sender's leaf as a commit leaves it, or `nil` if the put completes none.
	///
	/// Check it with `Seat.checkCommit` before keeping the group or reading `frame`.
	let committedLeaf: SeatView?

	/// Creates the result of opening a put.
	package init(frame: Data?, committedLeaf: SeatView?) {
		self.frame = frame
		self.committedLeaf = committedLeaf
	}
}
