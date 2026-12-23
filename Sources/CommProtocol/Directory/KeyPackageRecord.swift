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

/// Encodes as a byte string.
extension SlimKeyPackageRef: Codable {
	public init(from decoder: any Decoder) throws {
		self.init(try decoder.byteString())
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.singleValueContainer()
		try container.encode(bytes)
	}
}

/// The record that publishes a KeyPackage and the relay to deliver to, with the fields it
/// carries.
///
/// Nothing about them is checked, not even the signature. It is `Codable` for storage, not in the
/// encoding of its lexicon.
public struct KeyPackageRecord: Codable, Hashable, Sendable {
	/// The SlimMLS KeyPackage, as an `MLSMessage` of the `mls_slim_key_package` wire format.
	public let keyPackage: Data
	/// The large objects that the KeyPackage references, in any order. Each is in the TLS encoding
	/// that its reference hashes: `opaque<V>` for a key or a signature, and the `Credential` struct
	/// for a credential.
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

	/// Returns whether `relay` is a hostname and the record is signed by `descriptor`, for the
	/// repository of the DID that `descriptor` claims.
	///
	/// The parameters are those of `isSigned(by:reference:in:)`.
	func isValid(under descriptor: IdentityDescriptor, reference: SlimKeyPackageRef) -> Bool {
		relay.isHostname
			&& isSigned(by: descriptor, reference: reference, in: descriptor.claim.did)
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

extension String {
	/// Whether this is a hostname in ASCII, by the syntax of RFC 952 as RFC 1123 section 2.1
	/// changes it, with the length limits of the DNS.
	///
	/// The last label is not all digits: a hostname "can never have the dotted-decimal form
	/// #.#.#.#, since at least the highest-level component label will be alphabetic".
	fileprivate var isHostname: Bool {
		let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
		let hyphen = UInt8(ascii: "-")
		func isAllowed(_ byte: UInt8) -> Bool {
			switch byte {
			case UInt8(ascii: "a")...UInt8(ascii: "z"),
				UInt8(ascii: "A")...UInt8(ascii: "Z"), digits, hyphen:
				true
			default: false
			}
		}
		let labels = utf8.split(
			separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
		guard utf8.count <= 253, labels.last?.allSatisfy(digits.contains) == false else {
			return false
		}
		return labels.allSatisfy {
			(1...63).contains($0.count) && $0.allSatisfy(isAllowed)
				&& $0.first != hyphen && $0.last != hyphen
		}
	}
}
