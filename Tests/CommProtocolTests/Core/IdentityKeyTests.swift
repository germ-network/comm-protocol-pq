import Crypto
import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct IdentityKeyTests {
	/// Keys and signatures made with OpenSSL.
	struct Vector: Decodable {
		let suite: UInt16
		let scheme: UInt16
		let seed: HexData
		let publicKey: HexData
		let label: String
		let inputs: [HexData]
		let signature: HexData
	}

	private func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("identity-signatures", as: [Vector].self)
		#expect(vectors.map(\.scheme) == [0x0807, 0x0905])
		return vectors
	}

	private func signingKey(_ vector: Vector) throws -> IdentitySigningKey {
		let suite = try #require(ProtocolSuite(rawValue: vector.suite))
		let scheme = try #require(SignatureScheme(rawValue: vector.scheme))
		return try #require(
			IdentitySigningKey(suite: suite, scheme: scheme, seed: vector.seed.bytes))
	}

	private func verifyingKey(_ vector: Vector) throws -> IdentityVerifyingKey {
		let suite = try #require(ProtocolSuite(rawValue: vector.suite))
		let scheme = try #require(SignatureScheme(rawValue: vector.scheme))
		return try #require(
			IdentityVerifyingKey(
				suite: suite, scheme: scheme,
				rawRepresentation: vector.publicKey.bytes))
	}

	@Test("A seed gives the same public key as in another implementation")
	func derivesTheKnownPublicKey() throws {
		for vector in try vectors() {
			#expect(try signingKey(vector).verifyingKey == verifyingKey(vector))
		}
	}

	@Test("Signatures from another implementation verify")
	func verifiesKnownSignatures() throws {
		for vector in try vectors() {
			let key = try verifyingKey(vector)
			let label = try #require(Label(rawValue: vector.label))
			let inputs = vector.inputs.map { HashInput.bytes($0.bytes) }
			#expect(
				key.isValidSignature(
					vector.signature.bytes, under: label, over: inputs))
		}
	}

	@Test("A signature verifies only for its own key, label, inputs and bytes")
	func signatureIsBoundToWhatItCovers() throws {
		let inputs = [HashInput.utf8("from"), .utf8("to")]
		for vector in try vectors() {
			let signingKey = try signingKey(vector)
			let key = signingKey.verifyingKey
			let signature = try signingKey.signature(under: .succession, over: inputs)
			#expect(key.isValidSignature(signature, under: .succession, over: inputs))

			let slicedKey = try #require(
				IdentityVerifyingKey(
					suite: key.suite, scheme: key.scheme,
					rawRepresentation: key.rawRepresentation.asSlice))
			#expect(slicedKey == key)
			#expect(slicedKey.rawRepresentation.startIndex == 0)
			#expect(
				slicedKey.isValidSignature(
					signature.asSlice, under: .succession, over: inputs))

			let otherKey = try #require(
				IdentitySigningKey(
					suite: key.suite, scheme: key.scheme,
					seed: Data(repeating: 7, count: 32))
			).verifyingKey
			#expect(
				!otherKey.isValidSignature(
					signature, under: .succession, over: inputs))
			#expect(
				!key.isValidSignature(
					signature, under: .successionProof, over: inputs))
			#expect(
				!key.isValidSignature(
					signature, under: .succession, over: inputs.reversed()))
			#expect(
				!key.isValidSignature(
					signature, under: .succession, over: [.utf8("fromto")]))

			for index in [0, signature.count / 2, signature.count - 1] {
				var flipped = signature
				flipped[index] ^= 1
				#expect(
					!key.isValidSignature(
						flipped, under: .succession, over: inputs))
			}
			for malformed in [signature.dropLast(), signature + [0], Data()] {
				#expect(
					!key.isValidSignature(
						malformed, under: .succession, over: inputs))
			}
		}
	}

	@Test("An ML-DSA signature with an empty context is rejected")
	func rejectsEmptyContext() throws {
		let seed = Data(repeating: 1, count: 32)
		let privateKey = try MLDSA65.PrivateKey(seedRepresentation: seed, publicKey: nil)
		let key = try #require(
			IdentitySigningKey(suite: .suite1, scheme: .mldsa65, seed: seed)
		).verifyingKey
		let inputs = [HashInput.utf8("from"), .utf8("to")]
		let hash = ProtocolSuite.suite1.hash(under: .succession, over: inputs)

		let withContext = try privateKey.signature(
			for: hash, context: Data("comm-protocol/1".utf8))
		#expect(key.isValidSignature(withContext, under: .succession, over: inputs))
		let withoutContext = try privateKey.signature(for: hash)
		#expect(!key.isValidSignature(withoutContext, under: .succession, over: inputs))
	}

	@Test("A suite-0 signature over the hash without the prefix is rejected")
	func rejectsUnprefixedEd25519() throws {
		let seed = Data(repeating: 1, count: 32)
		let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
		let key = try #require(
			IdentitySigningKey(suite: .suite0, scheme: .ed25519, seed: seed)
		).verifyingKey
		let inputs = [HashInput.utf8("from"), .utf8("to")]
		let hash = ProtocolSuite.suite0.hash(under: .succession, over: inputs)

		let prefixed = try privateKey.signature(
			for: Data("comm-protocol/suite0-sign/1".utf8) + hash)
		#expect(key.isValidSignature(prefixed, under: .succession, over: inputs))
		let unprefixed = try privateKey.signature(for: hash)
		#expect(!key.isValidSignature(unprefixed, under: .succession, over: inputs))
	}

	@Test(
		"A suite-0 key signs under the succession label and no other",
		arguments: Label.allCases)
	func suite0SignsOnlySuccessions(label: Label) throws {
		let key = try #require(
			IdentitySigningKey(
				suite: .suite0, scheme: .ed25519,
				seed: Data(repeating: 1, count: 32)))
		let inputs = [HashInput.utf8("from"), .utf8("to")]
		if label == .succession {
			#expect(throws: Never.self) {
				try key.signature(under: label, over: inputs)
			}
		} else {
			#expect(throws: LabelNotAllowedError.self) {
				try key.signature(under: label, over: inputs)
			}
		}
	}

	@Test(
		"A suite-0 signature under a label other than succession is rejected, though otherwise valid",
		arguments: Label.allCases)
	func suite0VerifiesOnlySuccessions(label: Label) throws {
		let seed = Data(repeating: 1, count: 32)
		let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
		let key = try #require(
			IdentitySigningKey(suite: .suite0, scheme: .ed25519, seed: seed)
		).verifyingKey
		let inputs = [HashInput.utf8("from"), .utf8("to")]
		let message =
			Data("comm-protocol/suite0-sign/1".utf8)
			+ ProtocolSuite.suite0.hash(under: label, over: inputs)

		let signature = try privateKey.signature(for: message)
		#expect(privateKey.publicKey.isStrictlyValidSignature(signature, for: message))
		#expect(
			key.isValidSignature(signature, under: label, over: inputs)
				== (label == .succession))
	}

	@Test("A suite-1 key signs and verifies under every label", arguments: Label.allCases)
	func suite1SignsUnderEveryLabel(label: Label) throws {
		let key = try #require(
			IdentitySigningKey(
				suite: .suite1, scheme: .mldsa65,
				seed: Data(repeating: 1, count: 32)))
		let inputs = [HashInput.utf8("from"), .utf8("to")]
		let signature = try key.signature(under: label, over: inputs)
		#expect(key.verifyingKey.isValidSignature(signature, under: label, over: inputs))
	}

	@Test("A small-order suite-0 key is well formed but verifies nothing")
	func rejectsSmallOrderSuite0Key() throws {
		// This key is the identity point, so its signature satisfies the equation for
		// every message.
		let vector = try #require(
			try VectorFile.load(
				"ed25519-small-order", as: [StrictEd25519Tests.Vector].self
			).first)
		#expect(vector.publicKey.bytes == Data([1]) + Data(count: 31))
		let key = try #require(
			IdentityVerifyingKey(
				suite: .suite0, scheme: .ed25519,
				rawRepresentation: vector.publicKey.bytes))
		let inputs = [HashInput.utf8("from"), .utf8("to")]

		let message =
			Data("comm-protocol/suite0-sign/1".utf8)
			+ ProtocolSuite.suite0.hash(under: .succession, over: inputs)
		let plainKey = try Curve25519.Signing.PublicKey(
			rawRepresentation: vector.publicKey.bytes)
		#expect(plainKey.isValidSignature(vector.signature.bytes, for: message))
		#expect(
			!key.isValidSignature(
				vector.signature.bytes, under: .succession, over: inputs))
	}

	@Test("A key needs an algorithm of its suite, and the right length")
	func rejectsMalformedKeys() {
		let schemes:
			[(ProtocolSuite, SignatureScheme, other: SignatureScheme, length: Int)] = [
				(.suite0, .ed25519, .mldsa65, 32),
				(.suite1, .mldsa65, .ed25519, 1952),
			]
		for (suite, scheme, other, length) in schemes {
			func verifyingKey(_ scheme: SignatureScheme, length: Int)
				-> IdentityVerifyingKey?
			{
				IdentityVerifyingKey(
					suite: suite, scheme: scheme,
					rawRepresentation: Data(count: length))
			}
			#expect(verifyingKey(scheme, length: length) != nil)
			#expect(verifyingKey(scheme, length: length - 1) == nil)
			#expect(verifyingKey(scheme, length: length + 1) == nil)
			#expect(verifyingKey(other, length: other.publicKeyByteCount) == nil)

			func signingKey(_ scheme: SignatureScheme, length: Int)
				-> IdentitySigningKey?
			{
				IdentitySigningKey(
					suite: suite, scheme: scheme, seed: Data(count: length))
			}
			#expect(signingKey(scheme, length: 32) != nil)
			#expect(signingKey(scheme, length: 31) == nil)
			#expect(signingKey(scheme, length: 33) == nil)
			#expect(signingKey(other, length: 32) == nil)
		}
	}
}
