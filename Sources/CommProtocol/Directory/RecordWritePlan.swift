import Foundation

/// A KeyPackage to publish, with the identity key that signs its record.
public struct KeyPackagePublication: Sendable {
	let descriptor: IdentityDescriptor
	let signingKey: IdentitySigningKey
	let keyPackage: Data
	let objects: [Data]
	let relay: String
}

extension KeyPackagePublication {
	/// Creates a publication, or returns `nil` if `signingKey` is not the key of `descriptor`
	/// or is of suite 0, which is never published.
	///
	/// - Parameters:
	///   - keyPackage: A SlimMLS KeyPackage whose leaf credential names `descriptor` in the
	///     `prejoin` context.
	///   - objects: The large objects that `keyPackage` references.
	///   - relay: The hostname of the account's messaging relay.
	public init?(
		keyPackage: Data, objects: [Data], relay: String,
		descriptor: IdentityDescriptor, signingKey: IdentitySigningKey
	) {
		fatalError("unimplemented")
	}
}

/// An identity key to publish, with the successions that lead to it and its KeyPackage.
public struct IdentityPublication: Sendable {
	let keyPackage: KeyPackagePublication
	let hops: [SuccessionHop]

	/// Creates a publication of the identity key that signs `keyPackage`, or returns `nil`
	/// unless `hops` are valid successions that lead to it.
	///
	/// - Parameter hops: The most recent successions, oldest first: at least the last one, or
	///   none for a genesis. A reader that last saw a key from before the oldest sees a
	///   discontinuous change.
	public init?(keyPackage: KeyPackagePublication, hops: [SuccessionHop]) {
		fatalError("unimplemented")
	}
}

/// The predecessor protocol's record of a classical key, which the application makes.
public struct ClassicalDeclaration: Hashable, Sendable {
	/// The bytes of the record's `currentKey`.
	public let currentKey: Data
	/// The whole record as lexicon JSON.
	public let recordJSON: Data

	/// Creates a declaration from the record and its key.
	///
	/// The caller makes sure that `currentKey` is the one in `recordJSON`, which isn't read here.
	public init(currentKey: Data, recordJSON: Data) {
		self.currentKey = currentKey
		self.recordJSON = recordJSON
	}
}

/// What the owner's repository holds before a write.
///
/// "A writer MUST read the current records before writing" (spec section 6.1.5). List both
/// collections to find them all, and include a record that a reader would treat as absent. Leave
/// out one that these types can't hold, and set `omitsNewerRecords` if a newer client wrote it.
/// Any other is malformed, and a write to its path replaces it.
public struct PublishedRecords: Sendable {
	/// The key records, by the suite in their record key.
	public var currentKeys: [ProtocolSuite: CurrentKeyRecord]
	/// The KeyPackage records, by the suite in their record key.
	public var keyPackages: [ProtocolSuite: KeyPackageRecord]
	/// The bytes of `currentKey` in the declaration, or `nil` if there is no declaration.
	public var declaredKey: Data?
	/// Whether a key or KeyPackage record that is left out comes from a newer client: it has a
	/// field `sigVn` with `n` above 1, whatever else it has or lacks, or its record key is a
	/// suite this library doesn't support.
	public var omitsNewerRecords: Bool

	/// Creates a snapshot of the records.
	public init(
		currentKeys: [ProtocolSuite: CurrentKeyRecord] = [:],
		keyPackages: [ProtocolSuite: KeyPackageRecord] = [:],
		declaredKey: Data? = nil,
		omitsNewerRecords: Bool
	) {
		self.currentKeys = currentKeys
		self.keyPackages = keyPackages
		self.declaredKey = declaredKey
		self.omitsNewerRecords = omitsNewerRecords
	}
}

/// The highest counters that one lineage has published, or may have. Start a new lineage with new
/// ones.
///
/// The repository alone doesn't give them: a record can have been deleted, or its host can serve
/// an old one.
public struct RecordCounters: Codable, Hashable, Sendable {
	/// The highest counter, which "stays exact in JSON" (spec section 6.1.5).
	static let maximum: UInt64 = (1 << 53) - 1

	/// The highest counter of a key record.
	public internal(set) var currentKey: UInt64 = 0
	/// The highest counter of a KeyPackage record.
	public internal(set) var keyPackage: UInt64 = 0

	/// Creates the counters of a lineage that has published nothing.
	public init() {}
}

/// Why a write can't be made.
public enum RecordWriteError: Error {
	/// The repository has a record of a newer format or suite than this library writes, so only
	/// a newer client of the account may write.
	case newerFormat
	/// The published identity keys aren't those the write builds on: another holder of the
	/// identity key has replaced them, the successions were trimmed past them, or the write
	/// leaves out a suite that is published.
	///
	/// If they are of another lineage, start a new one. To publish the old lineage again, delete
	/// their records first; peers that have read them will refuse it.
	case notCurrent
	/// The successions don't start from the declared classical key, or a newer suite's lack the
	/// one from the older suite's descriptor. If the classical keys are no longer valid, delete
	/// the declaration first, in a write of the application's own.
	case missingHop
	/// The lineage has no higher counter left, and only a new lineage can be published.
	case countersExhausted
}

/// Records to write to the owner's repository in one atomic `com.atproto.repo.applyWrites`.
///
/// Store `counters` before applying the plan, since a write that seems to fail may have
/// succeeded. Holders of one identity key "serialize their writes" (spec section 6.1.5): make sure
/// that the repository hasn't changed since the `PublishedRecords` were read.
public struct RecordWritePlan: Sendable {
	/// The key records to write, by suite.
	public private(set) var currentKeys: [ProtocolSuite: CurrentKeyRecord] = [:]
	/// The KeyPackage records to write, by suite.
	public private(set) var keyPackages: [ProtocolSuite: KeyPackageRecord] = [:]
	/// The declaration to write, if any.
	public private(set) var declaration: ClassicalDeclaration?
	/// The records to delete.
	public private(set) var deletions: Set<RecordPath> = []
	/// The lineage's counters after this write.
	public private(set) var counters: RecordCounters

	/// Creates a plan that publishes an identity key with its KeyPackage: the first key of a
	/// lineage, a successor, or both keys of a migration to a newer suite.
	///
	/// Records of a suite that isn't published any more are deleted, which ends a migration.
	///
	/// - Parameters:
	///   - identity: The identity key to publish.
	///   - newer: During a suite migration, the identity key of the newer suite. Every write
	///     until the migration ends carries both.
	///   - declaration: A new declaration. Its key, or else that of the published one, has to be
	///     the root of the lineage, so a new lineage needs a new declaration.
	///   - published: The records in the repository.
	///   - counters: The lineage's counters after the last plan this writer made, or new ones.
	///   - keyPackageReference: Returns the reference to an encoded KeyPackage.
	/// - Throws: `RecordWriteError`, or an error from `keyPackageReference` or from signing.
	public init(
		publishing identity: IdentityPublication,
		migratingTo newer: IdentityPublication? = nil,
		declaration: ClassicalDeclaration? = nil,
		over published: PublishedRecords,
		counters: RecordCounters,
		keyPackageReference: (Data) throws -> SlimKeyPackageRef
	) throws {
		fatalError("unimplemented")
	}

	/// Creates a plan that replaces the KeyPackage, or the relay, of the published identity key.
	///
	/// - Parameters:
	///   - keyPackage: The KeyPackage to publish.
	///   - newer: During a suite migration, the KeyPackage of the newer suite. Every write until
	///     the migration ends carries both.
	///   - published: The records in the repository.
	///   - counters: The lineage's counters after the last plan this writer made, or new ones.
	///   - keyPackageReference: Returns the reference to an encoded KeyPackage.
	/// - Throws: `RecordWriteError`, or an error from `keyPackageReference` or from signing.
	public init(
		publishing keyPackage: KeyPackagePublication,
		migratingTo newer: KeyPackagePublication? = nil,
		over published: PublishedRecords,
		counters: RecordCounters,
		keyPackageReference: (Data) throws -> SlimKeyPackageRef
	) throws {
		fatalError("unimplemented")
	}
}
