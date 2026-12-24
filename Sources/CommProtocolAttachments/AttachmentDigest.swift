import Foundation
import RAAE

/// The digest that an `Attachment` and an `AudioParams.Checkpoint` carry, computed piece by piece.
///
/// It is the `LH` of [RAAE] under HKDF-SHA-256, not a hash of this protocol's own (spec section
/// 9.5). Compare it with `ciphertextDigest` after the whole blob, with `plaintextDigest` after the
/// whole plaintext, and with a checkpoint's `prefixDigest` after that checkpoint's segment.
public struct AttachmentDigest: Sendable {
	private var hash: LongHash

	/// Creates the digest of nothing.
	public init() {
		// It throws only for an unknown KDF.
		hash = try! LongHash(kdfID: 0x0001)
	}

	/// Appends `data` to what is digested.
	public mutating func update(with data: Data) {
		hash.update(data: data)
	}

	/// The 32-byte digest of everything appended so far.
	public var bytes: Data {
		Data(hash.finalize())
	}
}
