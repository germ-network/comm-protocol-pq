import AtprotoTypes
import AtprotoTypesVerify
import AtprotoTypesVerifyMocks
import Crypto
import Foundation

/// A repository that holds `records` by path, as a CAR file with every block.
///
/// The tree is one node, which the verifier accepts though no PDS would build it.
func repositoryCAR(
	of did: Atproto.DID, records: [String: DAGCBORValue], rev: String = "3lbwqrstuvwxy",
	signedBy key: P256.Signing.PrivateKey
) throws -> Data {
	let blocks = try repositoryBlocks(
		of: did, records: try records.mapValues(RepoFixture.block), rev: rev, signedBy: key)
	return RepoFixture.car(root: blocks[0].cid, blocks: blocks)
}

/// The blocks of such a repository: the commit, the tree, then the records in the order of their
/// paths.
func repositoryBlocks(
	of did: Atproto.DID, records: [String: RepoFixture.Block], rev: String = "3lbwqrstuvwxy",
	signedBy key: P256.Signing.PrivateKey
) throws -> [RepoFixture.Block] {
	let records = records.sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }
	let tree = try RepoFixture.block(
		RepoFixture.node(entries: records.map { (key: $0.key, value: $0.value.cid) }))
	let commit = try RepoFixture.block(
		RepoFixture.commit(did: did, dataRoot: tree.cid, rev: rev, signedBy: key))
	return [commit, tree] + records.map(\.value)
}

/// Records as a repository holds them, written out by hand from the lexicons.
enum SampleRecord {
	static let currentKey = DAGCBORValue.map([
		("$type", .string("lexicon.placeholder.messaging.currentKey")),
		("identityDescriptor", .bytes(Data([1, 2, 3, 4]))),
		(
			"succession",
			.array([
				.map([
					("from", .bytes(Data([5]))),
					("proof", .bytes(Data([6, 7]))),
				]),
				.map([
					("from", .bytes(Data([8]))),
					("proof", .bytes(Data([9, 10]))),
				]),
			])
		),
		("did", .string("did:web:key.example")),
		("counter", .integer(41)),
		("sigV1", .bytes(Data([11, 12]))),
	])

	static let keyPackage = DAGCBORValue.map([
		("$type", .string("lexicon.placeholder.messaging.keyPackage")),
		("keyPackage", .bytes(Data([21, 22]))),
		("objects", .array([.bytes(Data([23])), .bytes(Data([24, 25]))])),
		("relay", .string("relay.example")),
		("counter", .integer(42)),
		("sigV1", .bytes(Data([26, 27, 28, 29]))),
	])

	static let blueskyPolicy = DAGCBORValue.map([
		("$type", .string("lexicon.placeholder.messaging.bsky")),
		("policy", .string("follows")),
	])

	static let authority = DAGCBORValue.map([
		("$type", .string("lexicon.placeholder.messaging.authority")),
		("did", .string("did:web:served.example")),
		("proofs", .array([.bytes(Data([31, 32])), .bytes(Data([33]))])),
	])
}

extension DAGCBORValue {
	/// This map with one field changed or added, or removed if `value` is `nil`.
	func setting(_ key: String, to value: DAGCBORValue?) -> DAGCBORValue {
		guard case .map(let entries) = removing(key: key) else { return self }
		return .map(entries + (value.map { [(key: key, value: $0)] } ?? []))
	}
}

/// The audit log of a did:plc with one rotation key.
struct OperationLog {
	let did: Atproto.DID
	private(set) var entries: [Atproto.PLC.LogEntry]
	private let rotationKey = P256.Signing.PrivateKey()

	init(signingKey: any RepoFixturePublicKey) throws {
		let genesis = try PLCFixture.signed(
			Self.operation(
				rotationKey: rotationKey, signingKey: signingKey, after: nil),
			with: rotationKey)
		did = try PLCFixture.genesisDID(genesis)
		entries = [try PLCFixture.entry(genesis)]
	}

	/// Appends an operation that publishes `signingKey`, or none, after the last live one.
	mutating func append(
		signingKey: (any RepoFixturePublicKey)?, nullified: Bool = false,
		signedBy signer: P256.Signing.PrivateKey? = nil
	) throws {
		let operation = Self.operation(
			rotationKey: rotationKey, signingKey: signingKey, after: lastLive)
		entries.append(
			try PLCFixture.entry(
				PLCFixture.signed(operation, with: signer ?? rotationKey),
				nullified: nullified))
	}

	mutating func appendTombstone() throws {
		entries.append(
			try PLCFixture.entry(
				PLCFixture.signed(
					PLCFixture.unsignedTombstone(prev: lastLive),
					with: rotationKey)))
	}

	private var lastLive: Atproto.CID {
		entries.last { !$0.nullified }!.cid
	}

	private static func operation(
		rotationKey: P256.Signing.PrivateKey, signingKey: (any RepoFixturePublicKey)?,
		after previous: Atproto.CID?
	) -> DAGCBORValue {
		PLCFixture.unsignedOperation(
			rotationKeys: [PLCFixture.didKey(rotationKey.publicKey)],
			verificationMethods: signingKey.map {
				[(key: "atproto", value: PLCFixture.didKey($0))]
			} ?? [],
			alsoKnownAs: [], services: [], prev: previous)
	}
}

/// A P-256 key whose x coordinate is not below the field's prime, so it is no point of the curve.
struct InvalidPublicKey: RepoFixturePublicKey {
	let repoFixtureMulticodec: UInt64 = 0x1200
	let repoFixtureCompressedRepresentation = Data([2] + Array(repeating: 0xff, count: 32))
}

/// The JSON text of `object` with its keys sorted, by which two objects can be compared.
func sortedJSON(_ object: Any) throws -> String {
	String(
		decoding: try JSONSerialization.data(withJSONObject: object, options: .sortedKeys),
		as: UTF8.self)
}
