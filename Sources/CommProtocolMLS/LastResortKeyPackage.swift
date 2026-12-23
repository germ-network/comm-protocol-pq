import CommProtocol
import Crypto
import Foundation
import MLSCodec
import MLSCrypto
import MLSProfileSlim

/// A KeyPackage of this member's, with its private keys.
///
/// Store it before publishing the KeyPackage. A Welcome is opened with both, and the directory no
/// longer has the KeyPackage once it is replaced. "After replacing it, the owner keeps the old
/// KeyPackage's private keys until it has drained every mailbox, starting at least one day after
/// the replacement, and MUST delete them once the absence horizon has passed since that day" (spec
/// section 6.1.3).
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
		let signatureKey = try MLDSA65.PrivateKey()
		let leafKey = signatureKey.publicKey.rawRepresentation
		guard
			let (credentialType, credential) = try descriptor.prejoinCredential(
				for: leafKey, signedBy: signingKey)
		else { return nil }
		let (initSecretKey, initKey) = try sessionProvider.hpkeGenerateKeyPair()
		let (encryptionSecretKey, encryptionKey) =
			try sessionProvider.hpkeGenerateKeyPair()
		let signatureSecretKey = try MLS.SignatureSecretKey(signatureKey.seedRepresentation)

		// "GREASE values added to LeafNode.extensions need to be reflected in
		// LeafNode.capabilities.extensions" (RFC 9420 section 13.5).
		let unknownExtension = MLS.Extension(
			type: .init(rawValue: randomGREASEValue()), data: Data())
		let (keyPackages, carrier) = try MLS.Slim.KeyPackage.makeBatch(
			[
				.init(
					initKey: initKey, encryptionKey: encryptionKey,
					lifetime: .init(notBefore: 0, notAfter: .max),
					capabilities: .init(
						versions: [.mls10],
						cipherSuites: [
							.init(id: randomGREASEValue()),
							sessionProvider.cipherSuite,
						],
						extensions: [
							unknownExtension.type,
							MLS.Slim.Draft01.ExtensionType.slimMLS,
						],
						proposals: [.init(rawValue: randomGREASEValue())],
						credentials: [
							.init(rawValue: randomGREASEValue()),
							.init(rawValue: credentialType),
						]),
					leafExtensions: [unknownExtension],
					outerExtensions: [unknownExtension])
			],
			signatureKey: .init(leafKey),
			credential: .other(type: .init(rawValue: credentialType), data: credential),
			sign: {
				try sessionProvider.sign(
					privateKey: signatureSecretKey, content: $0.signContent)
			}, using: sessionProvider)

		let own = OwnKeyPackage(
			keyPackage: try MLS.Slim.Message.keyPackage(keyPackages[0]).mlsEncoded(),
			objects: try carrier.hpkePublicKeys.map { try $0.mlsEncoded() }
				+ carrier.signaturePublicKeys.map { try $0.mlsEncoded() }
				+ carrier.credentials.map { try $0.mlsEncoded() }
				+ carrier.signatures.map { try $0.mlsEncoded() },
			initKey: initSecretKey.data.withUnsafeBytes { Data($0) },
			encryptionKey: encryptionSecretKey.data.withUnsafeBytes { Data($0) },
			signatureKey: signatureKey.seedRepresentation)
		return KeyPackagePublication(
			keyPackage: own.keyPackage, objects: own.objects, relay: relay,
			descriptor: descriptor, signingKey: signingKey
		).map { ($0, own) }
	}
}

/// Returns one of the values that RFC 9420 section 13.5 reserves, 0x0A0A to 0xEAEA. A peer that
/// doesn't ignore unknown values then fails on every KeyPackage, not only on future ones.
private func randomGREASEValue() -> UInt16 {
	0x0A0A + 0x1010 * .random(in: 0..<15)
}
