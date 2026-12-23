import Crypto
import Foundation

@testable import CommProtocol

/// A session scheme that hides nothing: its Welcomes and messages are JSON.
struct InMemoryScheme: SessionScheme {
	/// The KeyPackages that MLS finds valid.
	let keyPackages: SampleKeyPackages
	/// The KeyPackages whose private keys this member has.
	var held: Set<SlimKeyPackageRef>
	/// The credential types that a group this scheme creates requires.
	var requiredCredentialTypes: Set<UInt16> = [0xF001]

	struct Failure: Error {}

	fileprivate struct Leaf: Codable {
		let credentialType: UInt16
		let credential: Data
		let key: Data
	}

	private struct Welcome: Codable {
		let seed: Data
		let initiator: SlimKeyPackageRef
		let recipient: SlimKeyPackageRef
		let requiredCredentialTypes: Set<UInt16>
		let introduction: Data

		var groupID: Data {
			Data(SHA256.hash(data: seed + initiator.bytes + recipient.bytes))
		}
	}

	private struct JoinState: Codable {
		let ownLeaf: Leaf
		let requiredCredentialTypes: Set<UInt16>
	}

	/// The leaf of each KeyPackage in `held`, which its owner has without reading a record.
	private var ownLeaves: [SlimKeyPackageRef: Leaf] {
		Dictionary(
			uniqueKeysWithValues: held.compactMap { reference in
				keyPackages.contents(of: reference).map { (reference, Leaf($0)) }
			})
	}

	func validatedContents(
		of keyPackage: Data, resolvingFrom objects: [Data]
	) -> KeyPackageContents? {
		keyPackages.validatedContents(of: keyPackage, resolvingFrom: objects)
	}

	func makeGroup(
		from own: CurrentKeyPackage, to peer: CurrentKeyPackage, introduction: Data
	) throws -> (group: InMemoryGroup, welcome: Data) {
		guard let ownLeaf = ownLeaves[own.reference],
			let peerContents = validatedContents(
				of: peer.record.keyPackage, resolvingFrom: peer.record.objects)
		else { throw Failure() }
		let welcome = Welcome(
			seed: Data(UUID().uuidString.utf8), initiator: own.reference,
			recipient: peer.reference, requiredCredentialTypes: requiredCredentialTypes,
			introduction: introduction)
		let group = InMemoryGroup(
			groupID: welcome.groupID, requiredCredentialTypes: requiredCredentialTypes,
			isInitiator: true, own: ownLeaf, peer: Leaf(peerContents))
		return (group, try JSONEncoder().encode(welcome))
	}

	func inspect(_ welcome: Data) -> InspectedWelcome? {
		guard let welcome = try? JSONDecoder().decode(Welcome.self, from: welcome),
			let ownLeaf = ownLeaves[welcome.recipient],
			let joinState = try? JSONEncoder().encode(
				JoinState(
					ownLeaf: ownLeaf,
					requiredCredentialTypes: welcome.requiredCredentialTypes))
		else { return nil }
		return InspectedWelcome(
			groupID: welcome.groupID, initiatorKeyPackage: welcome.initiator,
			introduction: welcome.introduction, joinState: joinState)
	}

	func join(_ welcome: InspectedWelcome, from initiator: KeyPackageRecord) -> InMemoryGroup? {
		guard
			let state = try? JSONDecoder().decode(
				JoinState.self, from: welcome.joinState),
			let peer = validatedContents(
				of: initiator.keyPackage, resolvingFrom: initiator.objects),
			peer.reference == welcome.initiatorKeyPackage
		else { return nil }
		return InMemoryGroup(
			groupID: welcome.groupID,
			requiredCredentialTypes: state.requiredCredentialTypes, isInitiator: false,
			own: state.ownLeaf, peer: Leaf(peer))
	}
}

extension InMemoryScheme.Leaf {
	fileprivate init(_ contents: KeyPackageContents) {
		self.init(
			credentialType: contents.credentialType, credential: contents.credential,
			key: contents.leafKey)
	}
}

/// A group whose messages anyone can read, and which takes each once, but none that was sent after
/// a commit it has not taken.
struct InMemoryGroup: SessionGroup {
	private struct Body: Codable {
		let groupID: Data
		let isFromInitiator: Bool
		let number: Int
		/// How many commits its sender made before it.
		let epoch: Int
		let frame: Data?
		let committedLeaf: InMemoryScheme.Leaf?
	}

	private let groupID: Data
	private let requiredCredentialTypes: Set<UInt16>
	private let isInitiator: Bool
	private var own: InMemoryScheme.Leaf
	private var peer: InMemoryScheme.Leaf
	private var sentCount = 0
	private var opened: Set<Int> = []
	private var ownEpoch = 0
	private var peerEpoch = 0
	private var nextLeaf: InMemoryScheme.Leaf?
	/// Whether this member may make a commit now. A test sets it: the group doesn't take turns.
	var isOwnTurn = true
	/// The signature scheme of the group's ciphersuite. A test may set another.
	var keyScheme: UInt16 = 0x0905

	fileprivate init(
		groupID: Data, requiredCredentialTypes: Set<UInt16>, isInitiator: Bool,
		own: InMemoryScheme.Leaf, peer: InMemoryScheme.Leaf
	) {
		self.groupID = groupID
		self.requiredCredentialTypes = requiredCredentialTypes
		self.isInitiator = isInitiator
		self.own = own
		self.peer = peer
	}

	var ownLeaf: SeatView { view(of: own) }
	var peerLeaf: SeatView { view(of: peer) }

	mutating func protect(
		_ frame: Data, certifyingNewLeafKeyWith makeCredential: ((Data) throws -> Data)?
	) throws -> Data {
		defer { nextLeaf = nil }
		if let makeCredential, isOwnTurn, nextLeaf == nil {
			let key = Data("leaf key \(sentCount) of \(isInitiator)".utf8)
			nextLeaf = InMemoryScheme.Leaf(
				credentialType: own.credentialType,
				credential: try makeCredential(key), key: key)
		}
		own = nextLeaf ?? own
		return try protect(frame, committing: nextLeaf)
	}

	/// Has the next call of `protect(_:certifyingNewLeafKeyWith:)` also make a commit that moves this member's leaf to `key`.
	mutating func prepareCommit(movingTo key: Data, with credential: Data) {
		nextLeaf = InMemoryScheme.Leaf(
			credentialType: own.credentialType, credential: credential, key: key)
	}

	/// Protects `frame`, if there is one, with a commit that moves this member's leaf to `key`.
	mutating func protect(_ frame: Data?, movingTo key: Data, with credential: Data) throws
		-> Data
	{
		own = InMemoryScheme.Leaf(
			credentialType: own.credentialType, credential: credential, key: key)
		return try protect(frame, committing: own)
	}

	/// Returns `body`, the last that this member protected, with a commit added that moves this
	/// member's leaf to `key`.
	mutating func addCommit(to body: Data, movingTo key: Data, with credential: Data) throws
		-> Data
	{
		let body = try JSONDecoder().decode(Body.self, from: body)
		own = InMemoryScheme.Leaf(
			credentialType: own.credentialType, credential: credential, key: key)
		ownEpoch += 1
		return try JSONEncoder().encode(
			Body(
				groupID: body.groupID, isFromInitiator: body.isFromInitiator,
				number: body.number, epoch: body.epoch, frame: body.frame,
				committedLeaf: own))
	}

	/// Returns the frame that `body` carries, which anyone can read.
	static func frame(in body: Data) throws -> Data? {
		try JSONDecoder().decode(Body.self, from: body).frame
	}

	mutating func unprotect(_ body: Data) throws -> UnprotectedBody {
		let body = try JSONDecoder().decode(Body.self, from: body)
		guard body.groupID == groupID, body.isFromInitiator != isInitiator,
			body.epoch <= peerEpoch, opened.insert(body.number).inserted
		else { throw InMemoryScheme.Failure() }
		if let leaf = body.committedLeaf {
			peer = leaf
			peerEpoch += 1
		}
		return UnprotectedBody(
			frame: body.frame, committedLeaf: body.committedLeaf.map(view))
	}

	private mutating func protect(
		_ frame: Data?, committing leaf: InMemoryScheme.Leaf?
	) throws -> Data {
		sentCount += 1
		defer { ownEpoch += leaf == nil ? 0 : 1 }
		return try JSONEncoder().encode(
			Body(
				groupID: groupID, isFromInitiator: isInitiator, number: sentCount,
				epoch: ownEpoch, frame: frame, committedLeaf: leaf))
	}

	private func view(of leaf: InMemoryScheme.Leaf) -> SeatView {
		SeatView(
			groupID: groupID, requiredCredentialTypes: requiredCredentialTypes,
			credentialType: leaf.credentialType, credential: leaf.credential,
			key: leaf.key, keyScheme: keyScheme)
	}
}

extension SessionGroup {
	/// Protects `frame` when there is no new identity key to take up.
	mutating func protect(_ frame: Data) throws -> Data {
		try protect(frame, certifyingNewLeafKeyWith: nil)
	}
}
