import Foundation

/// The record that publishes an identity key, with the fields it carries.
///
/// Nothing about them is checked, not even the signature.
public struct CurrentKeyRecord: Hashable, Sendable {
	/// A succession as the record carries it.
	public struct Hop: Hashable, Sendable {
		/// The encoded descriptor of the key that hands off.
		public let from: Data
		/// The encoded proof.
		public let proof: Data

		/// Creates a hop from its fields.
		public init(from: Data, proof: Data) {
			self.from = from
			self.proof = proof
		}
	}

	/// The encoded descriptor of the current identity key.
	public let identityDescriptor: Data
	/// The most recent successions, oldest first. The last leads to `identityDescriptor`.
	public let succession: [Hop]
	/// The DID that the key speaks for.
	public let did: DID
	/// The number of this write among the lineage's key records.
	public let counter: UInt64
	/// The signature in each field `sigVn`, by `n`.
	public let signatures: [UInt16: Data]

	/// Creates a record from the fields of one that was read.
	///
	/// - Parameter signatures: Every field `sigVn`, also those of versions this library doesn't
	///   know: the known signatures cover which versions are present.
	public init(
		identityDescriptor: Data, succession: [Hop], did: DID, counter: UInt64,
		signatures: [UInt16: Data]
	) {
		self.identityDescriptor = identityDescriptor
		self.succession = succession
		self.did = did
		self.counter = counter
		self.signatures = signatures
	}
}

extension CurrentKeyRecord {
	/// Creates the record that publishes `descriptor`, signed by its key.
	init(
		descriptor: IdentityDescriptor, hops: [SuccessionHop], counter: UInt64,
		signedBy signingKey: IdentitySigningKey
	) throws {
		let succession = try hops.map {
			Hop(
				from: try StrictCBOR.encode($0.predecessor),
				proof: try StrictCBOR.encode($0.proof))
		}
		let did = descriptor.claim.did
		let inputs = Self.signatureInputs(
			versions: [1], descriptor: descriptor, proofs: succession.map(\.proof),
			did: did, counter: counter)
		self.init(
			identityDescriptor: try StrictCBOR.encode(descriptor),
			succession: succession, did: did, counter: counter,
			signatures: [1: try signingKey.signature(under: .keyRecord, over: inputs)])
	}

	/// The successions, decoded on each access. Throws if one is malformed.
	///
	/// Whether they are valid, or lead to the record's descriptor, is not checked.
	public var hops: [SuccessionHop] {
		get throws {
			try succession.map {
				SuccessionHop(
					predecessor: try StrictCBOR.decodeCanonical(
						IdentityDescriptor.self, from: $0.from),
					proof: try StrictCBOR.decodeCanonical(
						SuccessionProof.self, from: $0.proof))
			}
		}
	}

	/// Returns the record's descriptor, or `nil` unless it is well formed, its key signed the
	/// fields of format version 1 for the record of its suite, and `counter` is in range.
	///
	/// A suite-0 descriptor is never a record's: its key signs the declaration and the hop from it,
	/// but no key record (spec section 7.3).
	///
	/// The caller checks that the record was read from that suite's path, and that `did` and the
	/// descriptor's claim are the repository's DID.
	func signedDescriptor() -> IdentityDescriptor? {
		guard counter <= RecordCounters.maximum, let signature = signatures[1],
			let descriptor = try? StrictCBOR.decodeCanonical(
				IdentityDescriptor.self, from: identityDescriptor),
			descriptor.key.suite != .suite0
		else { return nil }
		let inputs = Self.signatureInputs(
			versions: signatures.keys, descriptor: descriptor,
			proofs: succession.map(\.proof), did: did, counter: counter)
		return descriptor.key.isValidSignature(signature, under: .keyRecord, over: inputs)
			? descriptor : nil
	}

	/// What the identity key signs under `Label.keyRecord`.
	///
	/// - Parameter versions: Every format version the record has a signature for.
	static func signatureInputs(
		versions: some Sequence<UInt16>, descriptor: IdentityDescriptor, proofs: [Data],
		did: DID, counter: UInt64
	) -> [HashInput] {
		let path = RecordPath.currentKey(descriptor.key.suite)
		return [
			.versions(versions), .bytes(descriptor.reference.bytes),
			.list(.successionChain, proofs.map { .bytes($0) }),
			.bytes(did.utf8), .uint64(counter),
			.utf8(path.collection), .utf8(path.recordKey),
		]
	}
}

extension HashInput {
	/// The format versions that a record of the key directory has signatures for.
	static func versions(_ versions: some Sequence<UInt16>) -> HashInput {
		.list(.versions, versions.sorted().map { .uint16($0) })
	}
}
