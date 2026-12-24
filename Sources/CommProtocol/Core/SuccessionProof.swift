import Foundation

/// A hand-off from one identity key to the next in its lineage, signed by both.
///
/// Decoding one checks nothing but its form. `isValid(from:to:)` checks the hand-off.
public struct SuccessionProof: Hashable, Sendable {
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
	public init?(
		from predecessor: IdentityDescriptor, signedBy predecessorKey: IdentitySigningKey,
		to successor: IdentityDescriptor, signedBy successorKey: IdentitySigningKey
	) throws {
		guard predecessorKey.verifyingKey == predecessor.key,
			successorKey.verifyingKey == successor.key,
			Self.isSuccessor(successor, of: predecessor)
		else { return nil }
		from = predecessor.reference
		to = successor.reference
		let inputs = Self.signatureInputs(from: from, to: to)
		fromSignature = try predecessorKey.signature(under: .succession, over: inputs)
		toSignature = try successorKey.signature(under: .succession, over: inputs)
	}

	/// Returns whether this proves that `successor` succeeds `predecessor`, by the steps of spec
	/// section 5.2.
	///
	/// A key can validly hand off to several others, and a valid succession can still lack the
	/// endorsement that makes it continuous.
	func isValid(
		from predecessor: IdentityDescriptor, to successor: IdentityDescriptor
	) -> Bool {
		guard predecessor.reference == from, successor.reference == to,
			Self.isSuccessor(successor, of: predecessor)
		else { return false }
		let inputs = Self.signatureInputs(from: from, to: to)
		return predecessor.key.isValidSignature(
			fromSignature, under: .succession, over: inputs)
			&& successor.key.isValidSignature(
				toSignature, under: .succession, over: inputs)
	}

	/// Returns whether the fields of `successor` are ones that a successor of `predecessor` can
	/// have: steps 2 to 5 of spec section 5.2.
	private static func isSuccessor(
		_ successor: IdentityDescriptor, of predecessor: IdentityDescriptor
	) -> Bool {
		successor.lineage == predecessor.lineageID
			&& predecessor.depth < .max && successor.depth == predecessor.depth + 1
			&& successor.claim == predecessor.claim
			// The lineage already rules out a successor of suite 0, which has none, so
			// this matters only once there is a suite above 1.
			&& successor.key.suite.rawValue >= predecessor.key.suite.rawValue
	}

	/// The hash by which a key change authority endorses this succession.
	var proofHash: Data {
		get throws {
			// The deterministic encoding is also the bytes as carried, since
			// `StrictCBOR.decodeCanonical` accepts no other.
			from.suite.hash(
				under: .successionProof, over: [.bytes(try StrictCBOR.encode(self))]
			)
		}
	}

	/// What both identity keys sign under `Label.succession`.
	static func signatureInputs(
		from: IdentityDescriptorRef, to: IdentityDescriptorRef
	) -> [HashInput] {
		[.bytes(from.bytes), .bytes(to.bytes)]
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

	public init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		from = try container.decode(IdentityDescriptorRef.self, forKey: .from)
		to = try container.decode(IdentityDescriptorRef.self, forKey: .to)
		fromSignature = try container.superDecoder(forKey: .fromSignature).byteString()
		toSignature = try container.superDecoder(forKey: .toSignature).byteString()
	}

	public func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(from, forKey: .from)
		try container.encode(to, forKey: .to)
		try container.encode(fromSignature, forKey: .fromSignature)
		try container.encode(toSignature, forKey: .toSignature)
	}
}
