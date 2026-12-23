import Foundation

/// The record that publishes an identity key, with the fields it carries.
///
/// Nothing about them is checked. `signedDescriptor()` checks the signature.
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
		fatalError("unimplemented")
	}

	/// The successions, decoded on each access. Throws if one is malformed.
	///
	/// Whether they are valid, or lead to the record's descriptor, is not checked.
	public var hops: [SuccessionHop] {
		get throws {
			fatalError("unimplemented")
		}
	}

	/// Returns the record's descriptor, or `nil` unless it is well formed, its key signed the
	/// fields of format version 1 for the record of its suite, and `counter` is in range.
	///
	/// The caller checks that the record was read from that suite's path, and that `did` and the
	/// descriptor's claim are the repository's DID.
	func signedDescriptor() -> IdentityDescriptor? {
		fatalError("unimplemented")
	}

	/// What the identity key signs under `Label.keyRecord`.
	///
	/// - Parameter versions: Every format version the record has a signature for.
	static func signatureInputs(
		versions: some Sequence<UInt16>, descriptor: IdentityDescriptor, proofs: [Data],
		did: DID, counter: UInt64
	) -> [HashInput] {
		fatalError("unimplemented")
	}
}
