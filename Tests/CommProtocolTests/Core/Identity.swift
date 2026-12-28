import Crypto
import Foundation
import Testing

@testable import CommProtocol

/// An identity key with a descriptor of it.
struct Identity {
	let key: IdentitySigningKey
	let descriptor: IdentityDescriptor

	init(
		seed: Data, suite: ProtocolSuite = .suite1, claim: Claim = .atproto(aliceDID),
		lineage: LineageID? = nil, depth: UInt64 = 0, authority: DID? = nil
	) throws {
		key = try #require(
			IdentitySigningKey(
				suite: suite, scheme: suite == .suite0 ? .ed25519 : .mldsa65,
				seed: seed))
		descriptor = try #require(
			IdentityDescriptor(
				key: key.verifyingKey, claim: claim, lineage: lineage, depth: depth,
				authority: authority))
	}

	/// Returns an identity that can succeed this one, except for what the arguments change.
	func successor(
		seed: UInt8, claim: Claim? = nil, lineage: LineageID? = nil, depth: UInt64? = nil,
		authority: DID? = nil
	) throws -> Identity {
		try Identity(
			seed: Data(repeating: seed, count: 32), claim: claim ?? descriptor.claim,
			lineage: lineage ?? descriptor.lineageID,
			depth: depth ?? descriptor.depth + 1, authority: authority)
	}

	/// Returns a proof that names this identity and `successor`, with a good signature by each,
	/// whether or not the one can succeed the other.
	func proof(to successor: Identity) throws -> SuccessionProof {
		let (from, to) = (descriptor.reference, successor.descriptor.reference)
		let inputs = SuccessionProof.signatureInputs(from: from, to: to)
		return SuccessionProof(
			from: from, to: to,
			fromSignature: try key.signature(under: .succession, over: inputs),
			toSignature: try successor.key.signature(under: .succession, over: inputs))
	}
}

/// Returns a good signature under `label` by the suite-0 key that `seed` determines, made without
/// `IdentitySigningKey`, which refuses every label but `succession`.
func suite0Signature(seed: Data, under label: Label, over inputs: [HashInput]) throws -> Data {
	try Curve25519.Signing.PrivateKey(rawRepresentation: seed).signature(
		for: Data("comm-protocol/suite0-sign/1".utf8)
			+ ProtocolSuite.suite0.hash(under: label, over: inputs))
}
