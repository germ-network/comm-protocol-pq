import Crypto
import Foundation

extension Curve25519.Signing.PublicKey {
	/// Returns whether `signature` is valid for `message` by the rules of spec section 4.1,
	/// under which "every verifier reaches the same answer".
	///
	/// `isValidSignature` alone accepts some keys of small order and, with BoringSSL, some
	/// non-canonical keys.
	func isStrictlyValidSignature(_ signature: Data, for message: Data) -> Bool {
		Self.isCanonicalPointEncoding(rawRepresentation)
			&& Self.isCanonicalPointEncoding(signature.prefix(32))
			&& !Self.smallOrderYCoordinates.contains(
				Self.yCoordinate(of: rawRepresentation))
			&& isValidSignature(signature, for: message)
	}

	/// Returns whether RFC 8032 section 5.1.3 decodes `encoding`, leaving aside whether any
	/// point has its y-coordinate.
	static func isCanonicalPointEncoding(_ encoding: Data) -> Bool {
		guard encoding.count == 32, let last = encoding.last else { return false }
		let y = yCoordinate(of: encoding)
		// "If the resulting value is >= p, decoding fails."
		guard y.reversed().lexicographicallyPrecedes(fieldPrime.reversed()) else {
			return false
		}
		// "If x = 0, and x_0 = 1, decoding fails." x is 0 only where y is 1 or p − 1.
		let isNegative = last & 0x80 != 0
		return !(isNegative && (y == one || y == minusOne))
	}

	/// The y-coordinate of a 32-byte point encoding, little-endian, without the sign of x.
	private static func yCoordinate(of encoding: Data) -> [UInt8] {
		var y = [UInt8](encoding)
		y[31] &= 0x7f
		return y
	}

	/// p = 2^255 − 19, little-endian like every y-coordinate here.
	private static var fieldPrime: [UInt8] {
		[0xed] + [UInt8](repeating: 0xff, count: 30) + [0x7f]
	}
	private static var one: [UInt8] { [1] + [UInt8](repeating: 0, count: 31) }
	private static var minusOne: [UInt8] { [0xec] + fieldPrime.dropFirst() }

	/// The y-coordinates of the eight points whose order divides 8.
	private static var smallOrderYCoordinates: [[UInt8]] {
		[
			one,  // order 1
			minusOne,  // order 2
			[UInt8](repeating: 0, count: 32),  // order 4
			// order 8
			[
				0x26, 0xe8, 0x95, 0x8f, 0xc2, 0xb2, 0x27, 0xb0,
				0x45, 0xc3, 0xf4, 0x89, 0xf2, 0xef, 0x98, 0xf0,
				0xd5, 0xdf, 0xac, 0x05, 0xd3, 0xc6, 0x33, 0x39,
				0xb1, 0x38, 0x02, 0x88, 0x6d, 0x53, 0xfc, 0x05,
			],
			[
				0xc7, 0x17, 0x6a, 0x70, 0x3d, 0x4d, 0xd8, 0x4f,
				0xba, 0x3c, 0x0b, 0x76, 0x0d, 0x10, 0x67, 0x0f,
				0x2a, 0x20, 0x53, 0xfa, 0x2c, 0x39, 0xcc, 0xc6,
				0x4e, 0xc7, 0xfd, 0x77, 0x92, 0xac, 0x03, 0x7a,
			],
		]
	}
}
