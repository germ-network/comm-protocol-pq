import Crypto
import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct StrictEd25519Tests {
	struct Vector: Decodable {
		enum CodingKeys: String, CodingKey {
			case message, signature
			case publicKey = "pub_key"
		}

		let message: HexData
		let publicKey: HexData
		let signature: HexData
	}

	// cases.json of https://github.com/novifinancial/ed25519-speccheck at 6551933.
	@Test("Of the ed25519-speccheck cases, only 2 and 3 are valid")
	func matchesSpeccheck() throws {
		let vectors = try VectorFile.load("ed25519-speccheck", as: [Vector].self)
		#expect(vectors.count == 12)
		let valid = try vectors.indices.filter { index in
			let vector = vectors[index]
			let key = try Curve25519.Signing.PublicKey(
				rawRepresentation: vector.publicKey.bytes)
			let isValid = key.isStrictlyValidSignature(
				vector.signature.bytes, for: vector.message.bytes)
			#expect(
				key.isStrictlyValidSignature(
					vector.signature.bytes.asSlice,
					for: vector.message.bytes.asSlice) == isValid)
			return isValid
		}
		#expect(valid == [2, 3])
	}

	// Computed from the curve equation: S = r, R = [r]B, and a message for which k mod L is a
	// multiple of 8, so that [k]A is the identity.
	@Test(
		"Every encoding of a small-order key is rejected, though its signature satisfies the equation"
	)
	func rejectsSmallOrderKeys() throws {
		let vectors = try VectorFile.load("ed25519-small-order", as: [Vector].self)
		#expect(vectors.count == 14)
		for (index, vector) in vectors.enumerated() {
			let key = try Curve25519.Signing.PublicKey(
				rawRepresentation: vector.publicKey.bytes)
			let (signature, message) = (vector.signature.bytes, vector.message.bytes)
			#expect(!key.isStrictlyValidSignature(signature, for: message), "\(index)")
			// The first eight are canonical, so only the small-order rule rejects them.
			if index < 8 {
				#expect(key.isValidSignature(signature, for: message), "\(index)")
			}
		}
	}

	@Test("An encoding is canonical only with y below p, and no sign when x is 0")
	func recognisesCanonicalEncodings() {
		// Little-endian, with the sign of x in the top bit.
		func encoding(_ first: UInt8, _ middle: UInt8, _ last: UInt8) -> Data {
			Data([first]) + Data(repeating: middle, count: 30) + [last]
		}
		let canonical = [
			encoding(0, 0, 0), encoding(0, 0, 0x80),  // y = 0, where x is not 0
			encoding(1, 0, 0),  // y = 1
			encoding(2, 0, 0x80),
			encoding(0xec, 0xff, 0x7f),  // y = p − 1
			encoding(0xeb, 0xff, 0xff),
			encoding(0xff, 0xfe, 0x7f),
			encoding(0xff, 0xff, 0x7e),
		]
		let nonCanonical = [
			encoding(1, 0, 0x80),  // x = 0 with a sign
			encoding(0xec, 0xff, 0xff),
			encoding(0xed, 0xff, 0x7f), encoding(0xed, 0xff, 0xff),  // y = p
			encoding(0xee, 0xff, 0x7f), encoding(0xee, 0xff, 0xff),  // y = p + 1
			encoding(0xff, 0xff, 0x7f), encoding(0xff, 0xff, 0xff),  // y = p + 18
			Data(), Data(count: 31), Data(count: 33),
		]
		for bytes in canonical {
			#expect(Curve25519.Signing.PublicKey.isCanonicalPointEncoding(bytes))
			#expect(
				Curve25519.Signing.PublicKey.isCanonicalPointEncoding(bytes.asSlice)
			)
		}
		for bytes in nonCanonical {
			#expect(!Curve25519.Signing.PublicKey.isCanonicalPointEncoding(bytes))
			#expect(
				!Curve25519.Signing.PublicKey.isCanonicalPointEncoding(
					bytes.asSlice))
		}
	}
}

extension Data {
	/// The same bytes, as a slice whose indices do not start at 0.
	var asSlice: Data {
		(Data([0xff]) + self).dropFirst()
	}
}
