/// A DID's current KeyPackage and the relay to deliver to, checked by spec section 6.2.
///
/// Read it again for each new session: a Welcome is delivered at most one day after the reading that
/// its session was founded from (spec section 6.1.3).
public struct CurrentKeyPackage: Hashable, Sendable {
	/// The DID's current identity key, which signed the record and the leaf credential.
	let descriptor: IdentityDescriptor
	/// The reference to the KeyPackage.
	let reference: SlimKeyPackageRef
	/// The record that publishes the KeyPackage.
	package let record: KeyPackageRecord

	/// The hostname of the relay that receives the DID's messages.
	public var relay: String { record.relay }
}

extension KeyRecordReading {
	/// Reads the current KeyPackage of the DID and records it in this reading's pin, or returns
	/// `nil` and changes nothing if none of `records` is usable.
	///
	/// A record is unusable if it is invalid, not signed by the current key, or older than the pin
	/// by its counter or format version. All are while the key is unendorsed or stale: which key
	/// is current is then open. Of several usable ones, this takes the one with the highest
	/// counter.
	///
	/// Store the pin that this reading has after the call. With one from before it, an earlier
	/// KeyPackage could be replayed, such as one whose keys a removed device holds.
	///
	/// - Parameters:
	///   - records: The DID's KeyPackage records from the reader's key monitors, in any order.
	///   - validator: What checks KeyPackages by the rules of MLS.
	public mutating func pinKeyPackage(
		from records: [VerifiedRecord<KeyPackageRecord>],
		validatedBy validator: some KeyPackageValidating
	) -> CurrentKeyPackage? {
		guard var pin = usablePin else { return nil }
		// Of two records with one counter, which one is read must not depend on their order.
		let newestFirst = records.filter(pin.allows).sorted {
			($0.record.counter, $0.revision, $0.cid)
				> ($1.record.counter, $1.revision, $1.cid)
		}
		for verified in newestFirst {
			guard
				let keyPackage = CurrentKeyPackage(
					verified, of: pin.descriptor, validatedBy: validator)
			else { continue }
			pin.keyPackageRecord = .init(
				counter: verified.record.counter, cid: verified.cid)
			pin.formatVersion = verified.record.formatVersion
			if case .discontinuous = self {
				self = .discontinuous(pin)
			} else {
				self = .accepted(pin)
			}
			return keyPackage
		}
		return nil
	}

	/// The pin that this reading gives, or `nil` while which key is current is open.
	var usablePin: Pin? {
		switch self {
		case .accepted(let pin), .discontinuous(let pin): pin
		case .unendorsed, .stale: nil
		}
	}
}

extension CurrentKeyPackage {
	/// Reads a record under the current key of its DID, or returns `nil` if it is invalid.
	///
	/// The caller compares it with the pin.
	fileprivate init?(
		_ verified: VerifiedRecord<KeyPackageRecord>, of descriptor: IdentityDescriptor,
		validatedBy validator: some KeyPackageValidating
	) {
		let record = verified.record
		guard verified.repository == descriptor.claim.did,
			verified.path == .keyPackage(descriptor.key.suite),
			let contents = validator.validatedContents(
				of: record.keyPackage, resolvingFrom: record.objects),
			record.isValid(under: descriptor, reference: contents.reference),
			let credential = contents.prejoinCredential,
			credential.isSigned(by: descriptor, for: contents.leafKey)
		else { return nil }
		self.init(descriptor: descriptor, reference: contents.reference, record: record)
	}
}

extension Pin {
	/// Returns whether a KeyPackage record is neither a replay nor a downgrade to this pin.
	fileprivate func allows(_ verified: VerifiedRecord<KeyPackageRecord>) -> Bool {
		let counter = verified.record.counter
		let isReplay = keyPackageRecord.map {
			counter <= $0.counter && $0 != .init(counter: counter, cid: verified.cid)
		}
		return isReplay != true && verified.record.formatVersion >= formatVersion
	}
}

extension KeyPackageRecord {
	/// The highest version that the record has a signature for, or 0 if it has none.
	fileprivate var formatVersion: UInt16 { signatures.keys.max() ?? 0 }
}
