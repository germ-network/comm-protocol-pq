import CommProtocol
import Crypto
import Foundation
import MLSCodec
import MLSCrypto
import MLSProfileSlim

/// A KeyPackage of this member's, with its private keys.
///
/// Store it before publishing the KeyPackage. A Welcome is opened with both, and the directory no
/// longer has the KeyPackage once it is replaced. "After replacing it, the owner keeps the old KeyPackage's private
/// keys until it has drained every mailbox, starting at least one day after the replacement, and MUST
/// delete them once the absence horizon has passed since that day" (spec section 6.1.3).
public struct OwnKeyPackage: Codable, Sendable {
	/// The KeyPackage, encoded as in a `KeyPackageRecord`.
	let keyPackage: Data
	/// The large objects that it references, encoded as in a `KeyPackageRecord`.
	let objects: [Data]
	/// The HPKE private key that opens Welcomes.
	let initKey: Data
	/// The HPKE private key of the leaf's `encryption_key`.
	let encryptionKey: Data
	/// The seed of the leaf's `signature_key`.
	let signatureKey: Data
}

extension KeyPackagePublication {
	/// Makes a KeyPackage to publish, with new keys, or returns `nil` if `signingKey` is not the key
	/// of `descriptor` or is of suite 0.
	///
	/// "The KeyPackage is a last-resort KeyPackage, used by every initiator until replaced" (spec
	/// section 6.1.3), so its lifetime is unlimited.
	///
	/// - Parameters:
	///   - relay: The hostname of the account's messaging relay.
	///   - descriptor: The descriptor that the leaf credential names.
	///   - signingKey: The identity key that signs the leaf credential and the record.
	public static func makeLastResort(
		relay: String, descriptor: IdentityDescriptor, signingKey: IdentitySigningKey
	) throws -> (publication: KeyPackagePublication, ownKeyPackage: OwnKeyPackage)? {
		fatalError("unimplemented")
	}
}
