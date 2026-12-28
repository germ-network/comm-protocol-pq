import Crypto
import Foundation
import Testing

@testable import CommProtocol

/// One side of a session: an identity with a KeyPackage it published.
struct Member {
	let identity: Identity
	let keyPackage: KeyPackageContents
	let record: VerifiedRecord<KeyPackageRecord>

	/// Creates a member whose KeyPackage is `keyPackage`, or a good one named `name`.
	init(
		_ identity: Identity, _ name: String, keyPackage: KeyPackageContents? = nil,
		counter: UInt64 = 1, relay: String? = nil
	) throws {
		self.identity = identity
		self.keyPackage = try keyPackage ?? identity.keyPackage(name)
		record = try identity.keyPackageRecord(
			of: self.keyPackage, relay: relay ?? "\(name).example.com",
			counter: counter,
			in: identity.descriptor.claim.did)
	}

	/// The KeyPackage as others read it.
	var published: CurrentKeyPackage {
		CurrentKeyPackage(
			descriptor: identity.descriptor, reference: keyPackage.reference,
			record: record.record)
	}
}

extension InMemoryScheme {
	/// The scheme of the owner of `own`'s KeyPackage, which can read those of `others`.
	init(of own: Member, reading others: Member...) {
		self.init(
			keyPackages: SampleKeyPackages([own.keyPackage] + others.map(\.keyPackage)),
			held: [own.keyPackage.reference])
	}
}

/// What a founder tells a recipient with index 1.
let sampleIntroduction = Introduction(
	grants: [1: Supply(grants(1...2))], standingGrant: MailboxKey(number: 9))!

/// Returns `value` as it is after it was stored as JSON, and as CBOR.
func stored<Value: Codable>(_ value: Value) throws -> [Value] {
	[
		try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value)),
		try StrictCBOR.decode(Value.self, from: StrictCBOR.encode(value)),
	]
}

/// One member's side of a conversation with one other, as an application runs it.
///
/// It stores the conversation after every call, and goes on with what it reads back.
struct Side {
	/// The member with each KeyPackage it has published, the current one last.
	var members: [Member]
	/// The member's key record, as others read it.
	var keyRecord: VerifiedRecord<CurrentKeyRecord>
	/// The successions that the key record carries.
	var hops: [SuccessionHop] = []
	/// The last digit of the TID of the commit that published the key record, at most 7.
	private var revision = 3
	var pool: GrantPool
	var chat: Conversation<InMemoryGroup>
	/// Whether it is stored as JSON after each call, and then as CBOR.
	var stores = [true, true]

	/// Creates a side whose pool has the grants numbered `numbers`.
	init(
		_ member: Member, with peer: DID, grants numbers: ClosedRange<UInt8>,
		standingGrant: UInt8
	) throws {
		members = [member]
		keyRecord = try member.identity.keyRecord(at: revision)
		pool = GrantPool(relay: member.published.relay)
		pool.add(grants(numbers, host: member.published.relay))
		chat = try #require(
			Conversation(
				as: member.identity.descriptor, with: peer,
				standingGrant: MailboxKey(number: standingGrant)))
	}

	var member: Member { members.last! }

	/// Whether this member has to start or accept a session to send with its current identity key.
	var needsSession: Bool {
		chat.needsSession(as: member.identity.descriptor)
	}

	/// The scheme of this member, which can read the KeyPackages of `other`.
	func scheme(reading other: Side? = nil) -> InMemoryScheme {
		InMemoryScheme(
			keyPackages: SampleKeyPackages(
				(members + (other?.members ?? [])).map(\.keyPackage)),
			held: Set(members.map(\.keyPackage.reference)))
	}

	/// This member's records, as others read them.
	func records(at now: Date = midnight) -> PeerRecords {
		PeerRecords(keys: [keyRecord], keyPackages: [member.record], readAt: now)
	}

	mutating func store() throws {
		for format in stores.indices where stores[format] {
			chat = try stored(chat)[format]
		}
	}

	/// Founds a session with the other, whose Welcome says `text` if there is one.
	@discardableResult
	mutating func start(
		with other: Side, saying text: String? = nil, in thread: ThreadID? = nil,
		at now: Date = midnight
	) throws -> MessageRef? {
		let reference = try chat.startSession(
			with: other.records(at: now), from: member.published,
			sending: text.map { .text($0) }, in: thread, drawingOn: &pool,
			by: scheme(reading: other), now: now)
		try store()
		return reference
	}

	/// Accepts the oldest pending Welcome.
	///
	/// - Parameter own: This member's descriptors, or `nil` for all it ever had.
	@discardableResult
	mutating func accept(
		from other: Side, as own: [IdentityDescriptor]? = nil, at now: Date = midnight
	) throws -> Bool {
		let isAccepted = chat.accept(
			try #require(chat.welcomes.first), isAdmitted: true,
			with: other.records(at: now),
			as: own ?? members.map(\.identity.descriptor),
			by: scheme(reading: other), now: now)
		try store()
		return isAccepted
	}

	/// Says `text` in the active session.
	///
	/// - Parameter identity: The identity to take up, if its leaf doesn't present that yet.
	@discardableResult
	mutating func say(
		_ text: String, in thread: ThreadID? = nil, replacing write: MessageRef? = nil,
		as identity: Identity? = nil, at now: Date = midnight
	) throws -> MessageRef {
		let reference = try chat.send(
			.text(text, replacing: write), in: thread, takingUp: identity?.published(),
			drawingOn: &pool, now: now)
		try store()
		return reference
	}

	/// Takes what the other side's relay client delivers.
	mutating func receive(_ delivery: Delivery, at now: Date = midnight) throws {
		switch delivery {
		case .message(let body, let address):
			chat.receive(
				body, through: DeliveryRoute(address?.key), by: scheme(), now: now)
		case .welcome(let welcome, let standingGrant):
			chat.receive(
				try #require(welcome.deliverableBody(at: now)),
				through: DeliveryRoute(standingGrant), by: scheme(), now: now)
		}
		try store()
	}

	/// Founds a session that `other` accepts at once.
	mutating func start(joinedBy other: inout Side, at now: Date = midnight) throws {
		try start(with: other, at: now)
		let welcome = chat.deliveries.removeLast()
		try other.receive(welcome, at: now)
		try other.accept(from: self, at: now)
	}

	/// Publishes a KeyPackage of `identity`, or of the current one, in place of the current one.
	mutating func replaceKeyPackage(of identity: Identity? = nil) throws {
		let count = members.count + 1
		members.append(
			try Member(
				identity ?? member.identity, "\(chat.own) \(count)",
				counter: UInt64(count), relay: member.published.relay))
	}

	/// Hands off to a new identity key, and publishes it with a KeyPackage.
	///
	/// - Parameter hasHop: Whether the key record has the hop to it, so that others can follow.
	mutating func succeed(seed: UInt8, withHop hasHop: Bool = true) throws {
		let successor = try member.identity.successor(seed: seed)
		hops = hasHop ? hops + [try member.identity.hop(to: successor)] : []
		revision += 1
		keyRecord = try successor.keyRecord(
			through: hops, counter: successor.descriptor.depth + 1, at: revision)
		try replaceKeyPackage(of: successor)
	}

	/// Publishes a new identity key that nothing links to the one before. The conversation doesn't
	/// know of it yet.
	mutating func publishLineage(seed: UInt8) throws {
		let identity = try Identity(
			seed: Data(repeating: seed, count: 32),
			claim: member.identity.descriptor.claim)
		hops = []
		revision += 1
		keyRecord = try identity.keyRecord(at: revision)
		try replaceKeyPackage(of: identity)
	}

	/// Goes on under a new identity key that nothing links to the one before, and publishes it.
	mutating func startLineage(seed: UInt8, standingGrant: UInt8) throws {
		try publishLineage(seed: seed)
		chat.startLineage(
			as: member.identity.descriptor,
			standingGrant: MailboxKey(number: standingGrant), now: midnight)
		try store()
	}

	/// Returns a message in which this side's first session carries `frame`.
	mutating func protect(_ frame: CohortEnvelope, to key: MailboxKey) throws -> Delivery {
		let body = try chat.sessions[0].session.group.protect(StrictCBOR.encode(frame))
		return .message(body, to: .standingGrant(key))
	}

	/// Says `text` with a commit by which this member's leaf takes up `identity`, as another client
	/// may, whether or not this library would.
	///
	/// - Parameter credential: The leaf's credential, or `nil` for a good one.
	mutating func say(
		_ text: String, takingUp identity: Identity, forging credential: Data? = nil,
		at now: Date = midnight
	) throws {
		try say(text, at: now)
		guard case .message(let body, let address) = chat.deliveries.removeLast(),
			let index = chat.sessions.firstIndex(where: {
				$0.id == chat.activeSessionID
			})
		else { throw InMemoryScheme.Failure() }
		var session = chat.sessions[index].session
		let key = Data("leaf key for \(text)".utf8)
		let credential =
			try credential
			?? identity.leafCredential(
				in: .oneToOne(groupID: chat.sessions[index].id), for: key)
		let committing = try session.group.addCommit(
			to: body, movingTo: key, with: credential)
		let verdict = session.ownSeat.checkCommit(to: session.group.ownLeaf) { _ in
			identity.descriptor
		}
		session.ownSeat = verdict.seat ?? session.ownSeat
		chat.sessions[index].session = session
		chat.deliveries.append(.message(committing, to: address))
		try store()
	}

	/// Reads the records of `other`, or others.
	@discardableResult
	mutating func refresh(
		from other: Side, with records: PeerRecords? = nil, at now: Date = midnight,
		accepting reading: KeyRecordReading? = nil
	) throws -> KeyRecordReading? {
		let reading = chat.refresh(
			with: records ?? other.records(at: now), by: scheme(reading: other),
			now: now, accepting: reading)
		try store()
		return reading
	}

	/// Delivers everything there is to deliver.
	mutating func deliver(to other: inout Side, at now: Date = midnight) throws {
		while let delivery = chat.deliveries.first {
			try other.receive(delivery, at: now)
			chat.deliveries.removeFirst()
			try store()
		}
	}
}

let carolDID = DID("did:plc:carol")!

/// The record in which Carol endorses every succession that `side` has published.
func endorsement(of side: Side) throws -> VerifiedRecord<AuthorityRecord> {
	VerifiedRecord(
		AuthorityRecord(
			did: side.chat.own, proofs: try side.hops.map { try $0.proof.proofHash }),
		in: carolDID, at: .authority(for: side.chat.own), cid: "authority record",
		revision: "3l22222222222")
}

/// Alice and Bob, who have nothing of each other.
///
/// - Parameter authority: Whose endorsement the successions from their first keys need.
func makeStrangers(authority: DID? = nil) throws -> (alice: Side, bob: Side) {
	let alice = try Member(
		Identity(seed: Data(repeating: 1, count: 32), authority: authority), "alice")
	let bob = try Member(
		Identity(
			seed: Data(repeating: 2, count: 32), claim: .atproto(bobDID),
			authority: authority), "bob")
	return (
		try Side(alice, with: bobDID, grants: 1...60, standingGrant: 201),
		try Side(bob, with: aliceDID, grants: 101...160, standingGrant: 202)
	)
}

/// Alice and Bob in a session that Alice founded, and in which Bob has written "Hi" and Alice has
/// received it.
func makeAcquaintances(authority: DID? = nil) throws -> (alice: Side, bob: Side) {
	var (alice, bob) = try makeStrangers(authority: authority)
	try alice.start(with: bob)
	try alice.deliver(to: &bob)
	try bob.accept(from: alice)
	try bob.say("Hi")
	try bob.deliver(to: &alice)
	return (alice, bob)
}

extension Content {
	/// A text whose salt is made from it.
	static func text(_ text: String, replacing write: MessageRef? = nil) -> Content {
		Content(
			salt: Data(SHA256.hash(data: Data(text.utf8)).prefix(16)), sentAt: 0,
			body: Body(.plainText(text)), replaces: write)!
	}
}

extension Write {
	var text: String? {
		if case .plainText(let text) = content.body.media { text } else { nil }
	}
}

extension Conversation {
	/// The texts of all messages, in alphabetical order.
	var texts: [String] { messages.all.compactMap(\.latest.text).sorted() }

	/// Everything that is stored, to compare one value with itself after a call.
	var snapshot: Data {
		get throws { try StrictCBOR.encode(self) }
	}
}

extension DeliveryAddress {
	var key: MailboxKey {
		switch self {
		case .grant(let grant): grant.key
		case .standingGrant(let key): key
		}
	}
}

extension DeliveryRoute {
	/// The way to the mailbox with that key, or to the DID mailbox of an admitted sender.
	init(_ key: MailboxKey?) {
		self = key.map(DeliveryRoute.mailbox) ?? .didMailbox(isAdmitted: true)
	}
}

extension Delivery {
	/// The body of a message.
	var body: Data? {
		if case .message(let body, _) = self { body } else { nil }
	}

	/// The body of a Welcome.
	var welcomeBody: Data? {
		if case .welcome(let welcome, _) = self {
			welcome.deliverableBody(at: midnight)
		} else {
			nil
		}
	}

	/// Returns what a Welcome that `side` can open says of its founder.
	func introduction(openedBy side: Side) throws -> Introduction? {
		try welcomeBody.flatMap(side.scheme().inspect).map {
			try StrictCBOR.decode(Introduction.self, from: $0.introduction)
		}
	}

	/// The frame of a message.
	var frame: CohortEnvelope? {
		get throws {
			try body.flatMap(InMemoryGroup.frame).map {
				try StrictCBOR.decode(CohortEnvelope.self, from: $0)
			}
		}
	}

	/// The grant that a message uses.
	var grant: Grant? {
		if case .message(_, .grant(let grant)) = self { grant } else { nil }
	}

	/// The same message, sent through the standing grant `key`.
	func redirected(to key: MailboxKey) throws -> Delivery {
		.message(try #require(body), to: .standingGrant(key))
	}

	/// The key of the mailbox it goes to, or `nil` for a DID mailbox.
	var key: MailboxKey? {
		switch self {
		case .message(_, let address): address?.key
		case .welcome(_, let standingGrant): standingGrant
		}
	}
}
