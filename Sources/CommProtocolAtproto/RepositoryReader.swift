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
		fatalError("unimplemented")
	}

	/// Creates a reader from the operation log of a did:plc.
	///
	/// - Parameters:
	///   - did: A did:plc.
	///   - log: The whole audit log, oldest first, with the nullified operations. Which ones are
	///     nullified, and that none is missing at the end, is the source's word.
	/// - Throws: An error if the log is not valid.
	public init(did: DID, log: [Atproto.PLC.LogEntry]) throws {
		fatalError("unimplemented")
	}

	/// Returns the key record of a suite.
	public func currentKey(
		of suite: ProtocolSuite, provenByCAR car: Data
	) throws -> VerifiedRecord<CurrentKeyRecord>? {
		fatalError("unimplemented")
	}

	/// Returns the KeyPackage record of a suite.
	public func keyPackage(
		of suite: ProtocolSuite, provenByCAR car: Data
	) throws -> VerifiedRecord<KeyPackageRecord>? {
		fatalError("unimplemented")
	}

	/// Returns a KeyPackage record that may have been replaced since, to check a Welcome that
	/// names its KeyPackage and for nothing else.
	///
	/// If the current signing key doesn't verify the proof, an earlier one that the DID's log
	/// proves may. Trying each checks the log up to it again, so the cost is quadratic in the
	/// length of the log: limit what you accept.
	public func replacedKeyPackage(
		of suite: ProtocolSuite, provenByCAR car: Data
	) throws -> VerifiedRecord<KeyPackageRecord>? {
		fatalError("unimplemented")
	}

	/// Returns the contact policy against the Bluesky graph.
	public func blueskyPolicy(
		provenByCAR car: Data
	) throws -> VerifiedRecord<BlueskyPolicyRecord>? {
		fatalError("unimplemented")
	}

	/// Returns the record in which this DID, as a key change authority, endorses the
	/// successions of `subject`.
	public func authority(
		for subject: DID, provenByCAR car: Data
	) throws -> VerifiedRecord<AuthorityRecord>? {
		fatalError("unimplemented")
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
