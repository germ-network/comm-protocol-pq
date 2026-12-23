import Foundation

/// A hand-off from one identity key to the next in its lineage, signed by both.
///
/// Decoding one checks nothing but its form. `isValid(from:to:)` checks the hand-off.
struct SuccessionProof: Hashable, Sendable {
	/// The descriptor of the key that hands off.
	let from: IdentityDescriptorRef
	/// The descriptor of the key that takes over.
	let to: IdentityDescriptorRef
	/// The signature by the key of `from`, which authorizes the new key.
	let fromSignature: Data
	/// The signature by the key of `to`, which shows that the new key is held.
	let toSignature: Data
}

extension SuccessionProof {
	/// Creates the proof that `successor` succeeds `predecessor`, or returns `nil` if it could
	/// not be valid: a key is not its descriptor's, or `successor` does not follow
	/// `predecessor`.
	init?(
		from predecessor: IdentityDescriptor, signedBy predecessorKey: IdentitySigningKey,
		to successor: IdentityDescriptor, signedBy successorKey: IdentitySigningKey
	) throws {
		fatalError("unimplemented")
	}

	/// Returns whether this proves that `successor` succeeds `predecessor`, by the steps of spec
	/// section 5.2.
	///
	/// A key can validly hand off to several others, and a valid succession can still lack the
	/// endorsement that makes it continuous.
	func isValid(
		from predecessor: IdentityDescriptor, to successor: IdentityDescriptor
	) -> Bool {
		fatalError("unimplemented")
	}

	/// The hash by which a key change authority endorses this succession.
	var proofHash: Data {
		get throws {
			fatalError("unimplemented")
		}
	}

	/// What both identity keys sign under `Label.succession`.
	static func signatureInputs(
		from: IdentityDescriptorRef, to: IdentityDescriptorRef
	) -> [HashInput] {
		fatalError("unimplemented")
	}
}

/// Encodes as the map of spec section 5.2. Read that encoding with `StrictCBOR.decodeCanonical`,
/// which rejects every other encoding of the same proof.
extension SuccessionProof: Codable {
	enum CodingKeys: Int, CodingKey {
		case from = 1
		case to = 2
		case fromSignature = 3
		case toSignature = 4
	}

	init(from decoder: any Decoder) throws {
		fatalError("unimplemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
