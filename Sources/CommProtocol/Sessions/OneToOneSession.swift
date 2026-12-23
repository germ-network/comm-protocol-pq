import Foundation

/// A 1:1 session: an MLS group of two, and what a member keeps about its leaves.
///
/// Each seat is that of the group's leaf, so set and store the three together.
struct OneToOneSession<Group: SessionGroup>: Codable, Sendable {
	/// The group.
	var group: Group
	/// This member's seat.
	var ownSeat: Seat
	/// The other member's seat.
	var peerSeat: Seat
	/// The depth that the peer's descriptor had when the session was formed.
	private let peerFormationDepth: UInt64

	/// The other member as the sender of this session's frames.
	var peer: SenderContext {
		let (own, peer) = (ownSeat.descriptor, peerSeat.descriptor)
		let cohort = Cohort([own.claim.did, peer.claim.did])
		return SenderContext(
			member: cohort.index(of: peer.claim.did)!, lineage: peer.lineageID,
			formationDepth: peerFormationDepth)
	}

	/// Creates the session of a new group, or returns `nil` if the other member's leaf is not a
	/// valid one of `peerDescriptor`, or both leaves are of one DID.
	///
	/// - Parameters:
	///   - ownSeat: The seat of the group's `ownLeaf`.
	///   - peerDescriptor: The descriptor that the other member's KeyPackage names.
	init?(_ group: Group, ownSeat: Seat, peerDescriptor: IdentityDescriptor) {
		let verdict = Seat.checkEntry(of: group.peerLeaf, beside: ownSeat) { _ in
			peerDescriptor
		}
		guard case .valid(let peerSeat) = verdict else { return nil }
		self.group = group
		self.ownSeat = ownSeat
		self.peerSeat = peerSeat
		peerFormationDepth = peerDescriptor.depth
	}
}

extension SessionScheme {
	/// Makes a session that this member founds with a peer, or returns `nil` if the two leaves
	/// can't form one, such as when both are of one DID.
	///
	/// The session becomes this member's active one.
	///
	/// - Parameters:
	///   - own: This member's current KeyPackage, as published: the recipient has to find it in
	///     the key directory.
	///   - peer: The peer's current KeyPackage.
	///   - readAt: When the record of `peer` was read from the key monitors.
	///   - introduction: What the peer needs to reach this member.
	func makeSession(
		from own: CurrentKeyPackage, to peer: CurrentKeyPackage, readAt: Date,
		introducing introduction: Introduction
	) throws -> (session: OneToOneSession<Group>, welcome: OutgoingWelcome)? {
		let (group, welcome) = try makeGroup(
			from: own, to: peer, introduction: StrictCBOR.encode(introduction))
		let verdict = Seat.checkEntry(of: group.ownLeaf, beside: nil) { _ in
			own.descriptor
		}
		guard case .valid(let ownSeat) = verdict,
			let session = OneToOneSession(
				group, ownSeat: ownSeat, peerDescriptor: peer.descriptor)
		else { return nil }
		return (
			session,
			OutgoingWelcome(
				welcome, to: group.ownLeaf.groupID, relay: peer.relay,
				readAt: readAt)
		)
	}
}

/// The Welcome to a session that this member founded, until it is delivered.
public struct OutgoingWelcome: Codable, Hashable, Sendable {
	/// The host of the recipient's relay.
	public let relay: String
	/// The `group_id` of the session.
	let groupID: Data
	private let body: Data
	/// The last moment at which it may be delivered.
	private let deadline: Date

	/// Creates the Welcome `body` to the group `groupID`, made with a KeyPackage whose record was read at `readAt` and
	/// names `relay`.
	fileprivate init(_ body: Data, to groupID: Data, relay: String, readAt: Date) {
		self.groupID = groupID
		self.body = body
		self.relay = relay
		deadline = readAt + 86_400
	}

	/// Returns the Welcome to deliver, or `nil` if it is too late. Then found another session, from
	/// a KeyPackage read again.
	///
	/// "An initiator reads the KeyPackage record at most one day before delivering a Welcome to
	/// it, and delivers a Welcome at most one day after founding its session" (spec section
	/// 6.1.3). Reading comes before founding, so the first limit is the one that counts.
	public func deliverableBody(at now: Date) -> Data? {
		now <= deadline ? body : nil
	}
}
