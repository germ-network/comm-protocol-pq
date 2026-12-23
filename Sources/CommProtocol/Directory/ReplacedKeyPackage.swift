/// A KeyPackage record that its owner may have replaced since.
///
/// It serves only to check the Welcome that names its KeyPackage, never to found a session. Store
/// it with a Welcome that is kept, and check it again before accepting: the initiator's identity
/// key can change in between.
public struct ReplacedKeyPackageRecord: Codable, Hashable, Sendable {
	/// The record's fields.
	package let record: KeyPackageRecord
	/// The DID whose repository held the record.
	let repository: DID
	/// The suite at whose path the record was.
	let suite: ProtocolSuite

	/// Creates one from a record read from the DID's repository, which can be the current one, or
	/// returns `nil` if its path is not a KeyPackage's.
	public init?(_ verified: VerifiedRecord<KeyPackageRecord>) {
		guard case .keyPackage(let suite) = verified.path else { return nil }
		record = verified.record
		repository = verified.repository
		self.suite = suite
	}
}

/// The KeyPackage that a Welcome's initiator founded the session with, checked by spec section
/// 6.2.
public struct ReplacedKeyPackage: Hashable, Sendable {
	/// The initiator's current identity key, which signed the record and the leaf credential.
	let descriptor: IdentityDescriptor
	/// The record that published the KeyPackage.
	public let record: ReplacedKeyPackageRecord
}

/// Whether the KeyPackage that a Welcome names is its initiator's, by the initiator's current
/// identity key.
public enum ReplacedKeyPackageReading: Hashable, Sendable {
	/// It is, so the Welcome may be accepted.
	case usable(ReplacedKeyPackage)
	/// It never will be: no session can use it, the key it names didn't sign its credential, or the
	/// current key is a continuous successor of the one it names. Discard the Welcome.
	case refused
	/// That can't be told yet: the initiator has no current key that is endorsed or accepted, or
	/// no valid record holds the KeyPackage, or it names an identity key that the reader doesn't
	/// know, which can be one that it has yet to read.
	///
	/// Hold the Welcome with any record that monitors gave for the KeyPackage, and read the key
	/// record and the KeyPackage record again: "the recipient holds the Welcome and MUST NOT
	/// accept it" (spec section 6.2), for no longer than any unresolvable reference (spec
	/// section 14.11).
	case unresolvable
}

extension ReplacedKeyPackageReading {
	/// Reads the KeyPackage that a Welcome names by `reference`.
	///
	/// It never moves a pin. The counter and format version of a record are not compared with it.
	///
	/// - Parameters:
	///   - records: The initiator's current KeyPackage records and, if none of them holds the
	///     KeyPackage, those that the reader's key monitors gave for `reference`, or the one kept
	///     with the Welcome.
	///   - keyReading: What the initiator's key record says now, or `nil` if none was usable.
	///   - validator: What checks KeyPackages by the rules of MLS.
	public init(
		of reference: SlimKeyPackageRef, from records: [ReplacedKeyPackageRecord],
		under keyReading: KeyRecordReading?,
		validatedBy validator: some KeyPackageValidating
	) {
		guard let pin = keyReading?.usablePin else {
			self = .unresolvable
			return
		}
		let descriptor = pin.descriptor
		// Only one suite's records are ever valid. Once there are two, "the DID's current
		// descriptor for that suite" (spec section 6.2) need not be the pinned one.
		let holders = records.filter {
			$0.repository == descriptor.claim.did && $0.suite == descriptor.key.suite
		}.compactMap { holder in
			validator.validatedContents(
				of: holder.record.keyPackage, resolvingFrom: holder.record.objects
			).map { (record: holder, contents: $0) }
		}.filter { $0.contents.reference == reference }
		guard let contents = holders.first?.contents else {
			self = .unresolvable
			return
		}

		// `reference` fixes the contents, so no other record can mend a fault in them.
		guard let credential = contents.prejoinCredential else {
			self = .refused
			return
		}
		guard credential.descriptor == descriptor.reference else {
			// Only a continuous predecessor is known never to be the current key again.
			self =
				pin.continuousPredecessors.contains(credential.descriptor)
				? .refused : .unresolvable
			return
		}
		guard credential.isSigned(by: descriptor, for: contents.leafKey) else {
			self = .refused
			return
		}

		let valid = holders.first {
			$0.record.record.isValid(under: descriptor, reference: reference)
		}
		self =
			valid.map { .usable(.init(descriptor: descriptor, record: $0.record)) }
			?? .unresolvable
	}
}
