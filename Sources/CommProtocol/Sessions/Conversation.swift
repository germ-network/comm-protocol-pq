import Foundation

/// One member's side of a conversation with one other: its sessions with the peer, what both have
/// written, and what is waiting.
///
/// It decides which session carries a message, whom to believe and what to keep waiting. The
/// application moves bytes, reads the key directory, and tells the time.
///
/// Store the conversation after each call that changes it, before anything it returned or put in
/// `deliveries` leaves the device. Everything still to be done is in it, so an application that
/// stops between two calls goes on from the last one stored. A call that throws changes nothing.
///
/// There is one conversation for each peer, and it keeps the peer's pin: a change of the peer's
/// identity key and what follows from it are one step. Keep it for as long as this member has the
/// private keys of a KeyPackage it published, even if the user declined the peer: without its
/// record, a captured Welcome could be accepted again.
///
/// Restoring an older copy would repeat numbers and message keys already used. After that, call
/// `startLineage(as:standingGrant:now:)` first.
public struct Conversation<Group: SessionGroup>: Codable, Sendable {
	/// The other member.
	public let peer: DID
	/// This member's DID.
	let own: DID

	/// What this member keeps about the peer's records, or `nil` before the first reading.
	public internal(set) var pin: Pin?
	/// The hostname of the relay that the peer's last KeyPackage record names, where its standing
	/// grant is used, or `nil` if none was read. Ask for it when delivering, not before.
	public internal(set) var peerRelay: String?
	/// Tells of the changes of the peer's identity key that nothing proves were the same user's,
	/// until the application has shown it and sets this to `nil`.
	public var keyChangeNotice: KeyChangeNotice?

	var sessions: [PooledSession<Group>] = []
	/// The session to send on, or `nil` if this member has to form one. It is never over, and this
	/// member's seat in it is of its current lineage.
	var activeSessionID: Data?
	var welcomeBook = WelcomeBook()
	/// The Welcomes that wait to be accepted with `accept`, or declined with `decline`.
	public internal(set) var welcomes: [PendingWelcome] = []
	var heldBodies: [HeldBody] = []
	/// When each body that needs no more attention came, by its SHA-256 digest.
	///
	/// A relay hands out a body again if the application stops before acknowledging it. Such a
	/// body can't be opened again, and would look like one that has to wait.
	var takenBodies: [Data: Date] = [:]

	/// What to deliver. Remove each once the peer's relay has accepted or refused it.
	public var deliveries: [Delivery] = []
	/// The grants given to and held from the peer.
	///
	/// Replace this member's standing grant here, and learn which to register or unregister.
	public var grants: GrantBook

	var received = StreamBook()
	var sent: SentStream<MessageRef>
	/// How many lineages this member sent under here before the current one.
	var ownViewOrdinal: UInt64 = 0
	/// What both have written.
	public internal(set) var messages = SlotBook()
	/// What came in a session that the peer's current identity key is no part of, oldest first. It
	/// may not be from the peer.
	///
	/// "Whether to show a frame that arrives on such a session is the application's to decide"
	/// (spec section 9.2). Pass one to `show(_:)`, or remove it.
	///
	/// If the peer's key didn't change since, someone made another successor of an earlier key. Its
	/// writes then rank by numbers of its choice, so that one shown can hide the peer's later edits.
	public var doubtfulWrites: [Write] = []
	var deliveryStates: [MessageRef: DeliveryState] = [:]

	/// Creates a conversation in which nothing was said, or returns `nil` if `peer` is the DID of
	/// `own`, or `pin` is another's.
	///
	/// - Parameters:
	///   - own: This member's current descriptor.
	///   - standingGrant: One taken from the pool.
	///   - pin: What this member already knows of the peer's identity key, such as a classical one.
	public init?(
		as own: IdentityDescriptor, with peer: DID, standingGrant: MailboxKey,
		pin: Pin? = nil
	) {
		let ownDID = own.claim.did
		let cohort = Cohort([ownDID, peer])
		guard peer != ownDID, pin == nil || pin?.descriptor.claim.did == peer,
			let ownIndex = cohort.index(of: ownDID)
		else { return nil }
		self.own = ownDID
		self.peer = peer
		self.pin = pin
		grants = GrantBook(
			ownIndex: ownIndex, memberCount: UInt64(cohort.members.count),
			standingGrant: standingGrant)
		sent = SentStream(ownIndex: ownIndex, lineage: own.lineageID)
	}

	/// Makes the session with that id the active one, or none.
	mutating func activate(_ id: Data?, now: Date) {
		if let index = sessions.firstIndex(where: { $0.id == activeSessionID }) {
			sessions[index].lastUsedAt = now
		}
		activeSessionID = id
	}

	var cohort: Cohort { Cohort([own, peer]) }
	var peerIndex: UInt64 { cohort.index(of: peer)! }
}

/// What the application read from the key directory about a conversation's peer.
///
/// Read them for the call they are passed to. All come from the reader's key monitors, in any
/// order.
public struct PeerRecords: Sendable {
	/// The peer's key records.
	public var keys: [VerifiedRecord<CurrentKeyRecord>]
	/// The records in which key change authorities endorse successions of the peer. Needed only
	/// after a reading that was `KeyRecordReading.unendorsed`.
	public var endorsements: [VerifiedRecord<AuthorityRecord>]
	/// The peer's current KeyPackage records.
	public var keyPackages: [VerifiedRecord<KeyPackageRecord>]
	/// The records that held a KeyPackage which a pending Welcome names and the peer has replaced.
	public var replacedKeyPackages: [ReplacedKeyPackageRecord]
	/// When `keyPackages` was read.
	public var readAt: Date

	/// Creates the records of one reading.
	public init(
		keys: [VerifiedRecord<CurrentKeyRecord>],
		endorsements: [VerifiedRecord<AuthorityRecord>] = [],
		keyPackages: [VerifiedRecord<KeyPackageRecord>] = [],
		replacedKeyPackages: [ReplacedKeyPackageRecord] = [], readAt: Date
	) {
		self.keys = keys
		self.endorsements = endorsements
		self.keyPackages = keyPackages
		self.replacedKeyPackages = replacedKeyPackages
		self.readAt = readAt
	}
}

/// Tells the user that the peer's identity key changed with no proof that the same user holds the
/// new one.
public struct KeyChangeNotice: Codable, Hashable, Sendable {
	/// How many of the peer's messages under the keys replaced never came, as far as its numbering
	/// tells.
	/// Whoever sent as the peer chose the numbers, so it can be any size.
	public let lostMessageCount: UInt64
}

/// A session of a conversation, and what this member keeps about its use.
struct PooledSession<Group: SessionGroup>: Codable, Sendable {
	var session: OneToOneSession<Group>
	/// When this member founded or accepted it.
	let formedAt: Date
	/// When it last was this member's active session, or a body was taken in it before it was over.
	var lastUsedAt: Date
	/// In a session that this member founded and the peer has not answered, the standing grant that
	/// its Introduction carried.
	var unansweredGrant: MailboxKey?
	/// Whether the peer's identity key changed discontinuously since, or the peer's seat no longer
	/// speaks for its DID. It stays so, even if the seat takes up the current key later.
	var isOver = false

	var id: Data { session.group.ownLeaf.groupID }
}

/// The way a body came to this member.
public enum DeliveryRoute: Codable, Hashable, Sendable {
	/// To the mailbox of a grant or a standing grant that this member gave the peer, by its key.
	case mailbox(MailboxKey)
	/// To the mailbox that this member's relay keeps for the peer's DID. `isAdmitted` tells whether
	/// this member's current contact policy admits the peer.
	case didMailbox(isAdmitted: Bool)
	/// To a mailbox grant of the predecessor protocol, which "bypasses the DID mailbox and contact
	/// policy" (spec section 7.3).
	case predecessorGrant

	/// The key of the mailbox, or `nil` for a way that names none.
	var key: MailboxKey? {
		if case .mailbox(let key) = self { key } else { nil }
	}
}

/// A Welcome that the peer sent and this member has not accepted yet.
public struct PendingWelcome: Codable, Identifiable, Sendable {
	let welcome: InspectedWelcome
	/// The way it came. If that is a mailbox, it is a standing grant's.
	let route: DeliveryRoute
	/// When it came.
	public let receivedAt: Date
	/// The records seen so far that hold the KeyPackage it names. Monitors serve a replaced one
	/// only for a while.
	var records: [ReplacedKeyPackageRecord] = []

	/// Whether the contact policy doesn't matter for it.
	var bypassesPolicy: Bool {
		if case .didMailbox = route { false } else { true }
	}
	/// Names the Welcome in the conversation.
	public var id: Data { welcome.groupID }
	/// Whether no record was seen yet that holds `initiatorKeyPackage`. It can't be accepted before.
	public var needsRecord: Bool { records.isEmpty }
	/// The KeyPackage the peer founded the session with.
	///
	/// If `needsRecord` is true after `refresh` with the peer's current records, the peer has
	/// replaced it. Get the record that held it from the key monitors at once, and call `refresh`
	/// with that.
	public var initiatorKeyPackage: SlimKeyPackageRef { welcome.initiatorKeyPackage }
}

/// The body of a put that can't be taken yet.
///
/// It is kept whole, not opened: whatever it would change, the peer's leaf included, waits with it.
struct HeldBody: Codable, Sendable {
	let body: Data
	/// The key of the mailbox it came to, or `nil` for the DID mailbox. It may then belong to a
	/// Welcome that this member never accepts.
	let key: MailboxKey?
	let receivedAt: Date
}

/// Something to deliver to the peer's relay.
public enum Delivery: Codable, Hashable, Sendable {
	/// A message, to the peer's DID mailbox if the address is `nil`. That is at the relay the peer's
	/// current KeyPackage record names.
	///
	/// If the relay refuses it, the message is lost, and the peer's next acknowledgement tells so.
	case message(Data, to: DeliveryAddress?)
	/// The Welcome to a session that this member founded, through a standing grant or, if that is
	/// `nil`, the peer's DID mailbox.
	///
	/// If the relay refuses it, try again or start another session. Leave it here until then: once it
	/// is too late to deliver it, `discardExpired` removes it, and `needsSession(as:)` is then true
	/// if that session was the active one. A first message in it is then lost too. The peer's next
	/// acknowledgement tells so, and only the user sends it again.
	case welcome(OutgoingWelcome, through: MailboxKey?)
}

/// What this member knows of the fate of a message it sent.
public enum DeliveryState: String, Codable, Sendable {
	/// Nothing yet. It stays so if the peer's identity key changes with no proof of continuity, and
	/// also after this member starts a new lineage.
	case sent
	/// The peer has it.
	case delivered
	/// The peer reported it missing. Show it as not delivered. Only the user sends it again, as a
	/// write that `replaces` it.
	case notDelivered
}

/// Why a conversation can't do what it was asked to.
public enum ConversationError: Error, Hashable, Sendable {
	/// There is no KeyPackage to start a session with: the peer has no usable identity key or
	/// KeyPackage in the records, or this member's own is of another lineage.
	case noUsableKeyPackage
	/// The pool has no grant to give the peer. Add some, and try again.
	case noGrants
	/// No session may be used to send with this member's identity key. Start one.
	case noSession
	/// This member holds no grant from the peer, and `peerRelay`, which it needs then, is `nil`.
	case unreachable
	/// The session scheme made a leaf that this protocol does not allow.
	case invalidLeaf
}
