import AtprotoTypes
import AtprotoTypesVerify
import CommProtocol
import Foundation

/// Reads a DID's directory records from the repository proofs that key monitors serve.
///
/// A proof is a CAR file, as `com.atproto.sync.getRecord` gives it. Get it from key monitors: a
/// reader "MUST NOT rely on records fetched only from the PDS" (spec section 6.2).
///
/// Each method checks the proof under the DID's current signing key, and throws if it fails, which
/// makes the record unavailable. It returns `nil` if the proof shows that there is no such record,
/// or one that hasn't the fields of its type, which counts as absent. What the record says is not
/// checked.
public struct RepositoryReader: Sendable {
	/// The DID whose repository is read.
	public let did: DID
	/// The DID's current document.
	let document: Atproto.DIDDocument
	/// The operations that prove the DID's earlier keys, oldest first, if any do.
	let log: [Atproto.PLC.LogEntry]

	/// Creates a reader that trusts a resolved DID document as it stands.
	///
	/// Use it for did:web. For did:plc, `init(did:log:)` also checks the document.
	///
	/// - Throws: `RepositoryError.didMismatch` if the document's `id` is not exactly `did`.
	public init(did: DID, document: Atproto.DIDDocument) throws {
		try self.init(did: did, document: document, log: [])
	}

	/// Creates a reader from the operation log of a did:plc.
	///
	/// - Parameters:
	///   - did: A did:plc.
	///   - log: The whole audit log, oldest first, with the nullified operations. Which ones are
	///     nullified, and that none is missing at the end, is the source's word.
	/// - Throws: An error if the log is not valid.
	public init(did: DID, log: [Atproto.PLC.LogEntry]) throws {
		let verified = try Atproto.PLC.Verifier().verifyLog(
			did: Atproto.DID(did), entries: log)
		try self.init(did: did, document: verified.document, log: log)
	}

	private init(
		did: DID, document: Atproto.DIDDocument, log: [Atproto.PLC.LogEntry]
	) throws {
		guard DID(document.id) == did else { throw RepositoryError.didMismatch }
		self.did = did
		self.document = document
		self.log = log
	}

	/// Returns the key record of a suite.
	public func currentKey(
		of suite: ProtocolSuite, provenByCAR car: Data
	) throws -> VerifiedRecord<CurrentKeyRecord>? {
		try record(
			at: .currentKey(suite), provenByCAR: car, under: document,
			decode: CurrentKeyRecord.init(dataModel:))
	}

	/// Returns the KeyPackage record of a suite.
	public func keyPackage(
		of suite: ProtocolSuite, provenByCAR car: Data
	) throws -> VerifiedRecord<KeyPackageRecord>? {
		try keyPackage(of: suite, provenByCAR: car, under: document)
	}

	/// Returns a KeyPackage record that may have been replaced since, to check a Welcome that
	/// names its KeyPackage and for nothing else.
	///
	/// If the current signing key doesn't verify the proof, an earlier one that the DID's log
	/// proves may. Trying each checks the log up to it again, so the cost is quadratic in the
	/// length of the log: limit what you accept.
	public func replacedKeyPackage(
		of suite: ProtocolSuite, provenByCAR car: Data
	) throws -> ReplacedKeyPackageRecord? {
		do {
			return try keyPackage(of: suite, provenByCAR: car, under: document)
				.flatMap(ReplacedKeyPackageRecord.init)
		} catch let error where isKeyFailure(error, under: document) {
			// The last live operation gives `document`. No key of a nullified one counts: the
			// verifier doesn't check who signed it.
			for index in log.indices.filter({ !log[$0].nullified }).dropLast()
				.reversed()
			{
				let earlier = try Atproto.PLC.Verifier().verifyLog(
					did: Atproto.DID(did), entries: Array(log[...index])
				).document
				do {
					return try keyPackage(
						of: suite, provenByCAR: car, under: earlier
					).flatMap(ReplacedKeyPackageRecord.init)
				} catch let error where isKeyFailure(error, under: earlier) {
					continue
				}
			}
			throw error
		}
	}

	/// Returns the contact policy against the Bluesky graph.
	public func blueskyPolicy(
		provenByCAR car: Data
	) throws -> VerifiedRecord<BlueskyPolicyRecord>? {
		try record(
			at: .blueskyPolicy, provenByCAR: car, under: document,
			decode: BlueskyPolicyRecord.init(dataModel:))
	}

	/// Returns the record in which this DID, as a key change authority, endorses the
	/// successions of `subject`.
	public func authority(
		for subject: DID, provenByCAR car: Data
	) throws -> VerifiedRecord<AuthorityRecord>? {
		try record(
			at: .authority(for: subject), provenByCAR: car, under: document,
			decode: AuthorityRecord.init(dataModel:))
	}

	private func keyPackage(
		of suite: ProtocolSuite, provenByCAR car: Data, under document: Atproto.DIDDocument
	) throws -> VerifiedRecord<KeyPackageRecord>? {
		try record(
			at: .keyPackage(suite), provenByCAR: car, under: document,
			decode: KeyPackageRecord.init(dataModel:))
	}

	private func record<Record>(
		at path: RecordPath, provenByCAR car: Data, under document: Atproto.DIDDocument,
		decode: (DAGCBORValue) -> Record?
	) throws -> VerifiedRecord<Record>? {
		let result = try Atproto.Repo.Verifier().verifyRecordProof(
			car: car, did: Atproto.DID(did),
			path: .init(
				collection: .init(string: path.collection), rkey: path.recordKey),
			document: document)
		guard case .present(let proof) = result else { return nil }
		// Readers compare revs as TIDs, and the verifier takes any string.
		_ = try Atproto.TID(string: proof.rev)
		// The decoder drops a byte order mark at the start of text, which signatures cover.
		guard let value = try? DAGCBORDecoder.decode(proof.block),
			DAGCBOREncoder.encode(value) == proof.block,
			let record = decode(value)
		else { return nil }
		return VerifiedRecord(
			record, in: did, at: path, cid: proof.cid.rawValue, revision: proof.rev)
	}

	/// Returns whether a proof failed because `document` has no usable signing key or its key
	/// didn't sign the commit, so that another document's key may verify it.
	private func isKeyFailure(_ error: any Error, under document: Atproto.DIDDocument) -> Bool {
		switch error as? Atproto.Repo.ProofError {
		// A key that isn't a point of its curve is only found to be bad when it is used.
		case .signatureDidNotVerify, .badMultibaseKey: true
		default:
			(try? RepoSigningKey(atprotoKeyIn: document, did: Atproto.DID(did))) == nil
		}
	}
}

/// Why a repository can't be read or written.
public enum RepositoryError: Error {
	/// A DID document or a write is for another DID.
	case didMismatch
	/// The repository changed while a write was planned, so nothing was written.
	case repositoryChanged
}

extension Atproto.DID {
	/// Creates the DID to resolve, or throws if its method is not one that atproto uses.
	public init(_ did: DID) throws {
		try self.init(string: did.description)
	}
}
