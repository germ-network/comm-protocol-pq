/// Where a record of the key directory is in a repository.
public enum RecordPath: Hashable, Sendable {
	/// The identity key of a suite.
	case currentKey(ProtocolSuite)
	/// The KeyPackage of a suite.
	case keyPackage(ProtocolSuite)
	/// The contact policy against the Bluesky graph.
	case blueskyPolicy
	/// The successions that an authority endorses for a DID, in the authority's repository.
	case authority(for: DID)
	/// The predecessor protocol's record of a classical key.
	case declaration

	/// The NSID of the record's collection.
	public var collection: String {
		switch self {
		case .currentKey: "lexicon.placeholder.messaging.currentKey"
		case .keyPackage: "lexicon.placeholder.messaging.keyPackage"
		case .blueskyPolicy: "lexicon.placeholder.messaging.bsky"
		case .authority: "lexicon.placeholder.messaging.authority"
		case .declaration: "com.germnetwork.declaration"
		}
	}

	/// The record's key in its collection.
	public var recordKey: String {
		switch self {
		case .currentKey(let suite), .keyPackage(let suite): String(suite.rawValue)
		case .blueskyPolicy, .declaration: "self"
		case .authority(let did): did.description
		}
	}
}

/// A record that was found in a DID's repository.
///
/// The repository proof of spec section 6.2 binds the record to the repository. Nothing in the
/// record itself is checked.
public struct VerifiedRecord<Record: Sendable>: Sendable {
	/// The record's fields.
	public let record: Record
	/// The DID whose repository holds the record.
	public let repository: DID
	/// Where in the repository the record is.
	public let path: RecordPath
	/// The record's CID. Records with the same CID are byte-identical.
	public let cid: String
	/// The `rev` of the commit that proves the record: a TID, which only gives an order.
	public let revision: String

	/// Creates a record from a repository proof that the caller has verified.
	package init(
		_ record: Record, in repository: DID, at path: RecordPath, cid: String,
		revision: String
	) {
		self.record = record
		self.repository = repository
		self.path = path
		self.cid = cid
		self.revision = revision
	}
}
