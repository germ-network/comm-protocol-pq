import Foundation

/// The grants and standing grants one member of a cohort has given the others, and holds from
/// them.
///
/// Members are named by member index. A call that names an index outside the cohort, or this
/// member's own where another's is expected, does nothing.
///
/// If this member starts a new lineage, it replaces its standing grant, so that every frame of its
/// new stream carries the new one until the others confirm it.
public struct GrantBook: Codable, Sendable {
	private struct Member: Codable {
		/// Given to this member and not known to be spent.
		var issued: [Grant] = []
		/// Has joined a session whose Introduction carried the current standing grant.
		var hasJoined = false
		/// Has confirmed a frame that carried the current standing grant.
		var hasConfirmed = false

		var held: [Grant] = []
		var heldStandingGrant: MailboxKey?
		/// The `seq` of the frame `heldStandingGrant` came in, 0 for an Introduction.
		var heldStandingGrantSeq: UInt64 = 0
	}

	private struct ReplacedStandingGrant: Codable {
		let key: MailboxKey
		let replacedAt: Date
	}

	/// This member's standing grant in the cohort, which a founder puts in its Introduction.
	public private(set) var standingGrant: MailboxKey
	private let ownIndex: UInt64
	private var members: [UInt64: Member]
	private var standingGrantIsFirst = true
	/// The first frame that carried `standingGrant` since it, or a member's lineage, last
	/// changed. Every later one carries it too, until every member holds it and this is `nil`.
	private var firstCarryingSeq: UInt64?
	private var replaced: [ReplacedStandingGrant] = []
	/// Every grant given, spent ones too, while the relay may still hold a delivery to it.
	private var given: [Grant] = []

	/// Creates the book of the member at `ownIndex` in a cohort of `memberCount`.
	///
	/// - Parameter standingGrant: one taken from the pool.
	init(ownIndex: UInt64, memberCount: UInt64, standingGrant: MailboxKey) {
		self.ownIndex = ownIndex
		self.standingGrant = standingGrant
		members = [:]
		for index in 0..<memberCount where index != ownIndex {
			members[index] = Member()
		}
	}

	// MARK: Giving grants

	/// Returns the grants to send now, by member index, and records them as given.
	///
	/// The result omits a member that is given nothing; if it is empty, the frame or Introduction
	/// carries no `grants`.
	///
	/// A member whose supply is below half of `target`, or that has to be given some, is topped up
	/// to it, as far as the pool goes. For an Introduction, `minimum` is 1: grants given before may
	/// have been in a Welcome that the member never accepted.
	///
	/// - Parameter minimum: How many grants every member is given, whatever its supply.
	mutating func topUp(
		from pool: inout GrantPool, now: Date, target: Int = 8, minimum: Int = 0
	) -> [UInt64: Supply] {
		var supplies: [UInt64: Supply] = [:]
		for (index, member) in members.sorted(by: { $0.key < $1.key }) {
			let supply = member.issued.filter { $0.countsTowardSupply(at: now) }
			guard supply.count * 2 < target || minimum > 0 else { continue }
			// The holder discards its grants for any other host once it is given one for this.
			let kept = supply.filter { $0.host == pool.relay }
			let drawn = pool.draw(max(target - kept.count, minimum), now: now)
			guard !drawn.isEmpty else { continue }
			members[index]?.issued = kept + drawn
			given += drawn
			supplies[index] = Supply(drawn)
		}
		return supplies
	}

	/// Records that a session message from `sender` arrived at the mailbox of `key`.
	///
	/// A grant is then spent, whichever member it was given to, and a standing grant means that
	/// the sender has no grant left. A Welcome is not recorded: it uses a standing grant
	/// whatever supply its sender has.
	///
	/// Call it only once a session that isn't over has opened the message. Until then nothing tells
	/// that it is from `sender`: whoever learnt of a mailbox can put a body there.
	mutating func recordDelivery(to key: MailboxKey, from sender: UInt64) {
		guard members[sender] != nil else { return }
		if key == standingGrant || replaced.contains(where: { $0.key == key }) {
			members[sender]?.issued = []
		} else {
			for index in members.keys {
				members[index]?.issued.removeAll { $0.key == key }
			}
		}
	}

	/// The keys of the mailboxes where a delivery belongs to this cohort: the registered standing
	/// grants, and the grants given to a member that a delivery may still be waiting at.
	///
	/// Fetch from the mailbox of a replaced standing grant once more before forgetting it.
	///
	/// - Complexity: O(*n*) in the number of these keys.
	public var ownMailboxKeys: Set<MailboxKey> {
		Set(registeredStandingGrants + given.map(\.key))
	}

	/// Forgets the grants given that expired an absence horizon ago, after which the relay holds
	/// no delivery to them.
	mutating func forgetExpiredGrants(now: Date) {
		let start = (now - Retention.absenceHorizon).timeIntervalSince1970
		given.removeAll { TimeInterval($0.expiry) <= start }
	}

	// MARK: Giving the standing grant

	/// Returns what the frame numbered `seq` carries as `standingGrant`.
	///
	/// Every frame this member sends has to ask, and carry the answer.
	mutating func includeStandingGrant(inFrame seq: UInt64) -> MailboxKey? {
		let everyMemberJoined = members.values.allSatisfy(\.hasJoined)
		guard !everyMemberConfirmed, !(standingGrantIsFirst && everyMemberJoined) else {
			firstCarryingSeq = nil
			return nil
		}
		firstCarryingSeq = firstCarryingSeq ?? seq
		return standingGrant
	}

	/// Records that `member` joined a session whose Introduction carried `key`.
	mutating func recordJoin(by member: UInt64, introducedWith key: MailboxKey) {
		guard key == standingGrant else { return }
		members[member]?.hasJoined = true
	}

	/// Records that this member's frame numbered `seq` became confirmed for `member`.
	///
	/// Confirmed is as the acknowledgement procedure defines it, not merely at or below an
	/// acknowledgement's `high`: a mark from a lineage of `member` other than the one the
	/// frame was sent to confirms nothing.
	mutating func recordConfirmation(
		ofFrame seq: UInt64, by member: UInt64
	) {
		guard let firstCarryingSeq, seq >= firstCarryingSeq else { return }
		members[member]?.hasConfirmed = true
	}

	/// Replaces this member's standing grant with one taken from the pool.
	public mutating func replaceStandingGrant(with key: MailboxKey, now: Date) {
		replaced.append(ReplacedStandingGrant(key: standingGrant, replacedAt: now))
		standingGrant = key
		standingGrantIsFirst = false
		firstCarryingSeq = nil
		for index in members.keys {
			members[index]?.hasJoined = false
			members[index]?.hasConfirmed = false
		}
	}

	/// The standing grants that have to be registered at this member's relay: the current one,
	/// and those replaced and not yet unregistered.
	public var registeredStandingGrants: [MailboxKey] {
		[standingGrant] + replaced.map(\.key)
	}

	/// Returns the replaced standing grants to unregister: all of them once every member has
	/// confirmed a frame that carried the current one, otherwise those replaced an absence
	/// horizon ago.
	public func standingGrantsToUnregister(now: Date) -> [MailboxKey] {
		replaced.filter {
			everyMemberConfirmed
				|| now.timeIntervalSince($0.replacedAt) >= Retention.absenceHorizon
		}.map(\.key)
	}

	/// Forgets a replaced standing grant that the relay no longer accepts.
	public mutating func forgetReplacedStandingGrant(_ key: MailboxKey) {
		replaced.removeAll { $0.key == key }
	}

	private var everyMemberConfirmed: Bool {
		members.values.allSatisfy(\.hasConfirmed)
	}

	// MARK: Holding others' grants

	/// Adds this member's own entry of the `grants` that `member` sent.
	///
	/// It displaces the grants held from `member` for any host it does not name. Pass in each
	/// frame's or Introduction's `grants` once, or a grant already used is held again.
	mutating func receive(grants: [UInt64: Supply], from member: UInt64) {
		guard var held = members[member]?.held,
			let received = grants[ownIndex]?.grants, !received.isEmpty
		else { return }
		let hosts = Set(received.map(\.host))
		held.removeAll { !hosts.contains($0.host) }
		for grant in received where !held.contains(where: { $0.key == grant.key }) {
			held.append(grant)
		}
		members[member]?.held = held
	}

	/// Takes the standing grant `member` sent in the frame numbered `seq` of its current
	/// stream, unless the one held came in a later frame.
	///
	/// The issuer unregisters an old one once its replacement is acknowledged, so a late frame
	/// must not bring it back. For the same reason, never pass one from a stream that
	/// `restartStream(of:)` closed.
	mutating func receive(
		standingGrant key: MailboxKey, from member: UInt64, inFrame seq: UInt64
	) {
		guard let holding = members[member], seq >= holding.heldStandingGrantSeq else {
			return
		}
		members[member]?.heldStandingGrant = key
		members[member]?.heldStandingGrantSeq = seq
	}

	/// Takes the standing grant in an Introduction `member` founded a session with, unless the
	/// one held came in a frame: a replacement always comes in a frame.
	///
	/// If the Introduction is the first news of a new lineage, call `restartStream(of:)`
	/// first, or its standing grant is ignored for the old lineage's.
	mutating func receive(
		introducedStandingGrant key: MailboxKey, from member: UInt64
	) {
		receive(standingGrant: key, from: member, inFrame: 0)
	}

	/// Returns where to deliver a message to `member`, using up the grant it returns.
	///
	/// The soonest-expiring grant comes first, then the standing grant. Returns `nil` if there
	/// is neither. Only then use the DID mailbox, where the relay learns who sends.
	mutating func takeAddress(for member: UInt64, now: Date) -> DeliveryAddress? {
		guard var held = members[member]?.held else { return nil }
		held.removeAll { !$0.isUsable(at: now) }
		let soonest = held.indices.min { held[$0].expiry < held[$1].expiry }
		let grant = soonest.map { held.remove(at: $0) }
		members[member]?.held = held
		return grant.map(DeliveryAddress.grant)
			?? members[member]?.heldStandingGrant.map(DeliveryAddress.standingGrant)
	}

	/// Returns the standing grant held from `member`, through which a Welcome can be delivered.
	func heldStandingGrant(from member: UInt64) -> MailboxKey? {
		members[member]?.heldStandingGrant
	}

	// MARK: New lineages

	/// Records that this member accepted a discontinuous change of `member`'s identity key,
	/// which closes the old stream.
	///
	/// A member that lost its state holds nothing it was given, so it is given a supply and the
	/// standing grant again. It doesn't know the mailboxes it gave either, so nothing stays held from
	/// it. Pass in nothing further from the old stream.
	mutating func restartStream(of member: UInt64) {
		guard members[member] != nil else { return }
		members[member]?.issued = []
		members[member]?.held = []
		members[member]?.heldStandingGrant = nil
		members[member]?.heldStandingGrantSeq = 0
		members[member]?.hasJoined = false
		members[member]?.hasConfirmed = false
		firstCarryingSeq = nil
	}
}

/// How to reach a member's mailbox.
public enum DeliveryAddress: Codable, Hashable, Sendable {
	/// At the relay the grant names.
	case grant(Grant)
	/// At the relay the member's current KeyPackage record names.
	case standingGrant(MailboxKey)
}
