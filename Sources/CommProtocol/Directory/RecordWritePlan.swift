import Foundation

/// A KeyPackage to publish, with the identity key that signs its record.
public struct KeyPackagePublication: Sendable {
	let descriptor: IdentityDescriptor
	let signingKey: IdentitySigningKey
	let keyPackage: Data
	let objects: [Data]
	let relay: String

	/// Creates a publication, or returns `nil` if `signingKey` is not the key of `descriptor`
	/// or is of suite 0, which is never published.
	///
	/// - Parameters:
	///   - keyPackage: A SlimMLS KeyPackage whose leaf credential names `descriptor` in the
	///     `prejoin` context, encoded as in a `KeyPackageRecord`.
	///   - objects: The large objects that `keyPackage` references, encoded as in a
	///     `KeyPackageRecord`.
	///   - relay: The hostname of the account's messaging relay.
	public init?(
		keyPackage: Data, objects: [Data], relay: String,
		descriptor: IdentityDescriptor, signingKey: IdentitySigningKey
	) {
		guard signingKey.verifyingKey == descriptor.key, descriptor.key.suite != .suite0
		else { return nil }
		self.descriptor = descriptor
		self.signingKey = signingKey
		self.keyPackage = keyPackage
		self.objects = objects
		self.relay = relay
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
	///   discontinuous change, unless a key monitor still has the hops between (spec section 5.3).
	public init?(keyPackage: KeyPackagePublication, hops: [SuccessionHop]) {
		let descriptor = keyPackage.descriptor
		guard hops.isEmpty == (descriptor.depth == 0),
			hops.areValid(leadingTo: descriptor)
		else { return nil }
		self.keyPackage = keyPackage
		self.hops = hops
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

/// What the repository of the publication's DID holds before a write.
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
/// an old one. All holders of the identity key need them: with new counters, a lineage that
/// another one has replaced can't be told from a new one.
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
	/// a newer client of the account may write. If no client of the account wrote it, delete it.
	case newerFormat
	/// The published identity keys aren't those the write builds on: another holder of the
	/// identity key has replaced them, the successions were trimmed past them, or the write
	/// leaves out a suite that is published.
	///
	/// If they are an old state of this lineage that the successions no longer reach, delete them.
	/// If they are of another lineage, start a new one. To publish the old lineage again, delete
	/// their records first; peers that have read them will refuse it. If they are only what a new
	/// lineage's first write failed to replace, plan that write again with new counters.
	///
	/// A record under suite 0 is never valid. Delete it.
	case notCurrent
	/// The successions don't start from the declared classical key. If the classical keys are no
	/// longer valid, delete the declaration first, in a write of the application's own.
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
	/// The suite whose records these are.
	public let suite: ProtocolSuite
	/// The key record to write, or `nil` if the published one stays.
	public let currentKey: CurrentKeyRecord?
	/// The KeyPackage record to write.
	public let keyPackage: KeyPackageRecord
	/// The declaration to write, if any.
	public let declaration: ClassicalDeclaration?
	/// The lineage's counters after this write.
	public let counters: RecordCounters

	/// Creates a plan that publishes an identity key with its KeyPackage: the first key of a
	/// lineage, or a successor.
	///
	/// - Parameters:
	///   - identity: The identity key to publish.
	///   - declaration: A new declaration. Its key, or else that of the published one, has to be
	///     the root of the lineage, so a new lineage needs a new declaration.
	///   - published: The records in the repository.
	///   - counters: The lineage's counters after the last plan that a holder made, or new ones.
	///   - keyPackageReference: Returns the reference to an encoded KeyPackage. Throws only if it
	///     is malformed or of a ciphersuite that no session uses: a published record whose reference
	///     can't be had is not counted.
	/// - Throws: `RecordWriteError`, or an error from `keyPackageReference` or from signing.
	public init(
		publishing identity: IdentityPublication,
		declaration: ClassicalDeclaration? = nil,
		over published: PublishedRecords,
		counters: RecordCounters,
		keyPackageReference: (Data) throws -> SlimKeyPackageRef
	) throws {
		let descriptor = identity.keyPackage.descriptor
		let predecessors = identity.hops.map(\.predecessor)
		suite = descriptor.key.suite
		try published.checkCanWrite(suite)

		var counters = counters
		if let current = published.validKey(of: suite, for: descriptor.claim) {
			if current.descriptor.lineageID == descriptor.lineageID {
				guard ([descriptor] + predecessors).contains(current.descriptor)
				else { throw RecordWriteError.notCurrent }
				counters.currentKey = max(counters.currentKey, current.counter)
			} else if counters.currentKey > 0 {
				// Readers that saw the published lineage supersede this one "MUST
				// reject the record" (spec section 6.2).
				throw RecordWriteError.notCurrent
			}
		}

		let root = (declaration?.currentKey ?? published.declaredKey).flatMap {
			IdentityDescriptor(declaredKey: $0, by: descriptor.claim.did)
		}
		// A published declaration with no valid key binds nothing, but a new one needs a key.
		guard root == nil ? declaration == nil : root == predecessors.first else {
			throw RecordWriteError.missingHop
		}

		keyPackage = try counters.keyPackageRecord(
			identity.keyPackage, signers: [descriptor] + predecessors, over: published,
			reference: keyPackageReference)
		counters.currentKey = try RecordCounters.next(after: counters.currentKey)
		currentKey = try CurrentKeyRecord(
			descriptor: descriptor, hops: identity.hops, counter: counters.currentKey,
			signedBy: identity.keyPackage.signingKey)
		self.declaration = declaration
		self.counters = counters
	}

	/// Creates a plan that replaces the KeyPackage, or the relay, of the published identity key.
	///
	/// - Parameters:
	///   - keyPackage: The KeyPackage to publish.
	///   - published: The records in the repository.
	///   - counters: The lineage's counters after the last plan that a holder made, or new ones.
	///   - keyPackageReference: Returns the reference to an encoded KeyPackage. Throws only if it
	///     is malformed or of a ciphersuite that no session uses: a published record whose reference
	///     can't be had is not counted.
	/// - Throws: `RecordWriteError`, or an error from `keyPackageReference` or from signing.
	public init(
		publishing keyPackage: KeyPackagePublication,
		over published: PublishedRecords,
		counters: RecordCounters,
		keyPackageReference: (Data) throws -> SlimKeyPackageRef
	) throws {
		let descriptor = keyPackage.descriptor
		suite = descriptor.key.suite
		try published.checkCanWrite(suite)
		guard let current = published.validKey(of: suite, for: descriptor.claim),
			current.descriptor == descriptor
		else { throw RecordWriteError.notCurrent }

		var counters = counters
		counters.currentKey = max(counters.currentKey, current.counter)
		self.keyPackage = try counters.keyPackageRecord(
			keyPackage, signers: [descriptor], over: published,
			reference: keyPackageReference)
		currentKey = nil
		declaration = nil
		self.counters = counters
	}
}

extension PublishedRecords {
	/// Throws unless a write of only the records of `suite` replaces no newer format, and leaves
	/// out no published suite.
	fileprivate func checkCanWrite(_ suite: ProtocolSuite) throws {
		// "One version number spans record types" (spec section 6.1.1).
		let versions =
			currentKeys.values.flatMap(\.signatures.keys)
			+ keyPackages.values.flatMap(\.signatures.keys)
		guard !omitsNewerRecords, versions.allSatisfy({ $0 <= 1 }) else {
			throw RecordWriteError.newerFormat
		}
		guard Set(currentKeys.keys).union(keyPackages.keys).isSubset(of: [suite]) else {
			throw RecordWriteError.notCurrent
		}
	}

	/// Returns the identity key that a reader finds for a suite, with its record's counter.
	fileprivate func validKey(
		of suite: ProtocolSuite, for claim: Claim
	) -> (descriptor: IdentityDescriptor, counter: UInt64)? {
		guard let record = currentKeys[suite], record.did == claim.did,
			let descriptor = record.signedDescriptor(),
			descriptor.key.suite == suite, descriptor.claim == claim
		else { return nil }
		return (descriptor, record.counter)
	}
}

extension RecordCounters {
	fileprivate static func next(after counter: UInt64) throws -> UInt64 {
		guard counter < maximum else { throw RecordWriteError.countersExhausted }
		return counter + 1
	}

	/// Creates the KeyPackage record of `publication`, and advances its counter past the
	/// published record's if one of `signers`, the lineage's descriptors, signed that.
	fileprivate mutating func keyPackageRecord(
		_ publication: KeyPackagePublication, signers: [IdentityDescriptor],
		over published: PublishedRecords,
		reference: (Data) throws -> SlimKeyPackageRef
	) throws -> KeyPackageRecord {
		let descriptor = publication.descriptor
		if let record = published.keyPackages[descriptor.key.suite],
			let recordReference = try? reference(record.keyPackage),
			signers.contains(where: {
				$0.key.suite == descriptor.key.suite
					&& record.isSigned(
						by: $0, reference: recordReference,
						in: descriptor.claim.did)
			})
		{
			keyPackage = max(keyPackage, record.counter)
		}
		keyPackage = try Self.next(after: keyPackage)
		return try KeyPackageRecord(
			publication, reference: try reference(publication.keyPackage),
			counter: keyPackage)
	}
}
