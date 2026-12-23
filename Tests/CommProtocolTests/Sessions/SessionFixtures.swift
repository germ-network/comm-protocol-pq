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
		counter: UInt64 = 1
	) throws {
		self.identity = identity
		self.keyPackage = try keyPackage ?? identity.keyPackage(name)
		record = try identity.keyPackageRecord(
			of: self.keyPackage, relay: "\(name).example.com", counter: counter,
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
		keyRecord = try member.identity.keyRecord(at: 3)
		pool = GrantPool(relay: member.published.relay)
		pool.add(grants(numbers, host: member.published.relay))
		chat = try #require(
			Conversation(
				as: member.identity.descriptor, with: peer,
				standingGrant: MailboxKey(number: standingGrant)))
	}

	var member: Member { members.last! }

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

	mutating func start(with other: Side, at now: Date = midnight) throws {
		try chat.startSession(
			with: other.records(at: now), from: member.published, drawingOn: &pool,
			by: scheme(reading: other), now: now)
		try store()
	}

	/// Accepts the oldest pending Welcome.
	@discardableResult
	mutating func accept(from other: Side, at now: Date = midnight) throws -> Bool {
		let isAccepted = chat.accept(
			try #require(chat.welcomes.first).id, isAdmitted: true,
			with: other.records(at: now), as: members.map(\.identity.descriptor),
			by: scheme(reading: other), now: now)
		try store()
		return isAccepted
	}

	@discardableResult
	mutating func say(
		_ text: String, in thread: ThreadID? = nil, replacing write: MessageRef? = nil,
		at now: Date = midnight
	) throws -> MessageRef {
		let reference = try chat.send(
			.text(text, replacing: write), in: thread, drawingOn: &pool, now: now)
		try store()
		return reference
	}

	/// Takes what the other side's relay client delivers.
	mutating func receive(_ delivery: Delivery, at now: Date = midnight) throws {
		switch delivery {
		case .message(let body, let address):
			chat.receive(body, at: address.key, by: scheme(), now: now)
		case .welcome(let welcome, let standingGrant):
			let body = try #require(welcome.deliverableBody(at: now))
			if let standingGrant {
				chat.receive(body, at: standingGrant, by: scheme(), now: now)
			} else {
				chat.receive(
					welcome: body, through: .didMailbox(isAdmitted: true),
					by: scheme(), now: now)
			}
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

	/// Delivers everything there is to deliver.
	mutating func deliver(to other: inout Side, at now: Date = midnight) throws {
		while let delivery = chat.deliveries.first {
			try other.receive(delivery, at: now)
			chat.deliveries.removeFirst()
			try store()
		}
	}
}

/// Alice and Bob, who have nothing of each other.
func makeStrangers() throws -> (alice: Side, bob: Side) {
	let alice = try Member(Identity(seed: Data(repeating: 1, count: 32)), "alice")
	let bob = try Member(
		Identity(seed: Data(repeating: 2, count: 32), claim: .atproto(bobDID)), "bob")
	return (
		try Side(alice, with: bobDID, grants: 1...60, standingGrant: 201),
		try Side(bob, with: aliceDID, grants: 101...160, standingGrant: 202)
	)
}

/// Alice and Bob in a session that Alice founded, and in which Bob has written "Hi" and Alice has
/// received it.
func makeAcquaintances() throws -> (alice: Side, bob: Side) {
	var (alice, bob) = try makeStrangers()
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

extension Delivery {
	/// The body of a message.
	var body: Data? {
		if case .message(let body, _) = self { body } else { nil }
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

	/// The key of the mailbox it goes to, or `nil` for a DID mailbox.
	var key: MailboxKey? {
		switch self {
		case .message(_, let address): address.key
		case .welcome(_, let standingGrant): standingGrant
		}
	}
}
