/// A DID's current KeyPackage and the relay to deliver to, checked by spec section 6.2.
///
/// Read it again for each new session: an initiator reads it "at most one day before delivering a
/// Welcome to it" (spec section 6.1.3).
public struct CurrentKeyPackage: Hashable, Sendable {
	/// The DID's current identity key, which signed the record and the leaf credential.
	let descriptor: IdentityDescriptor
	/// The reference to the KeyPackage.
	let reference: SlimKeyPackageRef
	/// The record that publishes the KeyPackage.
	let record: KeyPackageRecord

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
		fatalError("unimplemented")
	}
}
