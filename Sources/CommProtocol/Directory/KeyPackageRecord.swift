import Foundation

/// The reference to a SlimMLS KeyPackage, as [SLIM] computes it.
public struct SlimKeyPackageRef: Hashable, Sendable {
	/// The reference as it is carried and signed.
	public let bytes: Data

	/// Creates a reference that SlimMLS computed.
	public init(_ bytes: Data) {
		self.bytes = bytes
	}
}

/// The record that publishes a KeyPackage and the relay to deliver to, with the fields it
/// carries.
///
/// Nothing about them is checked, not even the signature. It is `Codable` for storage, not in the
/// encoding of its lexicon.
public struct KeyPackageRecord: Codable, Hashable, Sendable {
	/// The SlimMLS KeyPackage.
	public let keyPackage: Data
	/// The large objects that the KeyPackage references.
	public let objects: [Data]
	/// The hostname of the relay that receives the account's messages.
	public let relay: String
	/// The number of this write among the lineage's KeyPackage records.
	public let counter: UInt64
	/// The signature in each field `sigVn`, by `n`.
	public let signatures: [UInt16: Data]

	/// Creates a record from the fields of one that was read.
	///
	/// - Parameter signatures: Every field `sigVn`, also those of versions this library doesn't
	///   know: the known signatures cover which versions are present.
	public init(
		keyPackage: Data, objects: [Data], relay: String, counter: UInt64,
		signatures: [UInt16: Data]
	) {
		self.keyPackage = keyPackage
		self.objects = objects
		self.relay = relay
		self.counter = counter
		self.signatures = signatures
	}
}

extension KeyPackageRecord {
	/// Creates the record that publishes `publication`, signed by its identity key.
	init(
		_ publication: KeyPackagePublication, reference: SlimKeyPackageRef, counter: UInt64
	) throws {
		let descriptor = publication.descriptor
		let inputs = Self.signatureInputs(
			versions: [1], descriptor: descriptor, reference: reference,
			relay: publication.relay, counter: counter,
			repository: descriptor.claim.did)
		self.init(
			keyPackage: publication.keyPackage, objects: publication.objects,
			relay: publication.relay, counter: counter,
			signatures: [
				1: try publication.signingKey.signature(
					under: .keyPackageRecord, over: inputs)
			])
	}

	/// Returns whether the key of `descriptor` signed the fields of format version 1, for the
	/// record of the descriptor's suite in `repository`, and `counter` is in range.
	///
	/// The signature covers `objects` only through the references in the KeyPackage.
	///
	/// - Parameters:
	///   - descriptor: The descriptor in the DID's key record of the same suite. The caller
	///     checks that this record was read from that suite's path.
	///   - reference: The reference to `keyPackage`.
	func isSigned(
		by descriptor: IdentityDescriptor, reference: SlimKeyPackageRef,
		in repository: DID
	) -> Bool {
		guard counter <= RecordCounters.maximum, let signature = signatures[1] else {
			return false
		}
		let inputs = Self.signatureInputs(
			versions: signatures.keys, descriptor: descriptor, reference: reference,
			relay: relay, counter: counter, repository: repository)
		return descriptor.key.isValidSignature(
			signature, under: .keyPackageRecord, over: inputs)
	}

	/// What the identity key signs under `Label.keyPackageRecord`.
	///
	/// - Parameter versions: Every format version the record has a signature for.
	static func signatureInputs(
		versions: some Sequence<UInt16>, descriptor: IdentityDescriptor,
		reference: SlimKeyPackageRef, relay: String, counter: UInt64, repository: DID
	) -> [HashInput] {
		let path = RecordPath.keyPackage(descriptor.key.suite)
		return [
			.versions(versions), .bytes(descriptor.reference.bytes),
			.bytes(reference.bytes), .utf8(relay), .uint64(counter),
			.bytes(repository.utf8), .utf8(path.collection), .utf8(path.recordKey),
		]
	}
}
