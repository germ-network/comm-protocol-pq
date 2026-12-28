import CommProtocol
import Crypto
import Foundation
import SEAL

/// Why a blob or an attachment is refused, besides the errors of `SEAL` and `RAAE`.
public enum AttachmentError: Error, Hashable, Sendable {
	/// The attachment says that its plaintext is longer than the caller allows.
	case plaintextTooLong
	/// The blob isn't the one that the attachment names. Another copy of it may be.
	case wrongBlob
	/// The plaintext isn't what `plaintextDigest` claims, which is the sender's doing.
	case wrongPlaintext
}

/// Sealing and opening under SEAL-attachment with AES-256-GCM and HKDF-SHA-256 ([SEAL] section 7),
/// which spec section 9.5 fixes: it is "never named on the wire".
///
/// To name the geometry and reader types that these methods return, import `SEAL`.
extension Attachment {
	/// Seals `plaintext` under a fresh random key, and returns the attachment to send and the blob to
	/// store under its `ciphertextDigest`.
	///
	/// Keep both until the frame is acknowledged. To send the attachment again, use the same two
	/// values, and don't seal again.
	public static func seal(_ plaintext: Data) throws -> (attachment: Attachment, blob: Data) {
		let contentKey = SymmetricKey(size: .bits256)
		let plaintextDigest = digest(of: plaintext)
		let sealed = try scheme.seal(
			plaintext, cek: contentKey, globalAssociatedData: plaintextDigest)
		let attachment = Attachment(
			sealHeader: sealed.reference, ciphertextDigest: digest(of: sealed.object),
			plaintextDigest: plaintextDigest, plaintextLength: UInt64(plaintext.count),
			contentKey: contentKey.withUnsafeBytes { Data($0) })
		// It is `nil` only for a key that isn't 32 bytes.
		return (attachment!, sealed.object)
	}

	/// Returns where the header and each segment are in the blob, whose size is `objectByteCount`.
	///
	/// Never fetch more than that size.
	///
	/// - Parameter maxPlaintextLength: The longest plaintext that the caller takes, in bytes. The
	///   sender chose `plaintextLength`, so don't derive the limit from it.
	/// - Throws: `AttachmentError.plaintextTooLong` for a longer one, or one of more than
	///   `Int.max / 2` bytes.
	public func geometry(maxPlaintextLength: Int) throws -> SEALAttachmentGeometry {
		// The scheme lays out no plaintext longer than `Int.max / 2`.
		let limit = UInt64(max(0, min(maxPlaintextLength, Int.max / 2)))
		guard plaintextLength <= limit else { throw AttachmentError.plaintextTooLong }
		return try Self.scheme.geometry(plaintextByteCount: Int(plaintextLength))
	}

	/// Checks a whole blob, padding included, and returns its plaintext.
	///
	/// - Parameter maxPlaintextLength: As for `geometry(maxPlaintextLength:)`.
	/// - Throws: `AttachmentError.wrongBlob` for a blob to fetch again. Any other error is about the
	///   attachment itself, and no other copy of the blob will open.
	public func open(_ blob: Data, maxPlaintextLength: Int) throws -> Data {
		let geometry = try geometry(maxPlaintextLength: maxPlaintextLength)
		guard blob.count == geometry.objectByteCount,
			Self.digest(of: blob) == ciphertextDigest
		else { throw AttachmentError.wrongBlob }

		let reader = try makeReader(
			header: blob.prefix(geometry.headerByteCount),
			maxPlaintextLength: maxPlaintextLength)
		var plaintext = Data(capacity: Int(plaintextLength))
		for index in 0..<geometry.segmentCount {
			let range = geometry.ciphertextRange(ofSegment: index)!
			let ciphertext = blob.dropFirst(range.lowerBound).prefix(range.count)
			plaintext += try reader.decrypt(ciphertext, ofSegment: index)
		}
		guard Self.digest(of: plaintext) == plaintextDigest else {
			throw AttachmentError.wrongPlaintext
		}
		return plaintext
	}

	/// Checks the header of a blob against `sealHeader`, and returns a reader that opens its segments
	/// in any order, before the rest of the blob is there.
	///
	/// Each segment that the reader opens is the one the sender sealed at that index. What isn't
	/// checked is that the blob matches `ciphertextDigest`, including any padding after the header,
	/// and that the plaintext matches `plaintextDigest` and the checkpoints. To check those, append
	/// the blob, or the segments in order from the first, to an `AttachmentDigest`.
	///
	/// An error of the reader may come from a damaged copy of the blob or from the attachment itself.
	/// Only `ciphertextDigest`, over the whole blob, tells which.
	///
	/// - Parameters:
	///   - header: The first `headerByteCount` bytes of the blob, by its geometry.
	///   - maxPlaintextLength: As for `geometry(maxPlaintextLength:)`.
	public func makeReader(
		header: Data, maxPlaintextLength: Int
	) throws -> SEALAttachmentReader {
		_ = try geometry(maxPlaintextLength: maxPlaintextLength)
		return try Self.scheme.startDecryption(
			cek: SymmetricKey(data: contentKey), trustedReference: sealHeader,
			plaintextByteCount: Int(plaintextLength), header: header,
			globalAssociatedData: plaintextDigest)
	}

	private static var scheme: SEALAttachment {
		get throws { try SEALAttachment(aeadID: 0x0002, kdfID: 0x0001) }
	}

	private static func digest(of data: Data) -> Data {
		var digest = AttachmentDigest()
		digest.update(with: data)
		return digest.bytes
	}
}
