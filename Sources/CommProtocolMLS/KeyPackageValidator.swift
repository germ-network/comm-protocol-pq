import CommProtocol
import Foundation
import MLSCodec
import MLSCrypto
import MLSProfileSlim

/// The cryptography of ciphersuite 0x0021, the only one that sessions use.
///
/// It exists on every system that this package supports.
let sessionProvider = SwiftCryptoProvider().cipherSuiteProvider(for: .mlkem768Aes256Mldsa65)!

/// Checks the KeyPackages of the key directory with SlimMLS.
public struct KeyPackageValidator: KeyPackageValidating, Sendable {
	/// Creates a validator.
	public init() {}

	public func validatedContents(
		of keyPackage: Data, resolvingFrom objects: [Data]
	) -> KeyPackageContents? {
		guard let keyPackage = try? MLS.Slim.KeyPackage(published: keyPackage),
			let carrier = MLS.Slim.LargeObjectCarrier(
				objects, referencedBy: keyPackage),
			(try? checkRules(of: keyPackage, with: carrier)) != nil,
			case .keyPackage(let lifetime) = keyPackage.leafNode.source
		else { return nil }
		let capabilities = keyPackage.leafNode.capabilities
		// MLS checks a leaf for the capabilities that a group requires, which can't name these.
		guard capabilities.versions.contains(.mls10),
			capabilities.cipherSuites.contains(sessionProvider.cipherSuite),
			let reference = try? SlimKeyPackageRef(keyPackage)
		else { return nil }
		let (credentialType, credential) = carrier.credentials[0].typeAndContent
		return KeyPackageContents(
			reference: reference,
			cipherSuite: keyPackage.outerKeyPackage.cipherSuite.id,
			notBefore: lifetime.notBefore, notAfter: lifetime.notAfter,
			supportedCredentialTypes: Set(capabilities.credentials.map(\.rawValue)),
			credentialType: credentialType, credential: credential,
			leafKey: carrier.signaturePublicKeys[0].data)
	}
}

/// Throws unless `keyPackage` is valid by the rules of MLS and its leaf supports `slim_mls`,
/// whatever its lifetime is.
///
/// Founding a group is the only public way to the library's own checks. It doesn't notice that the
/// secrets here are made up, and the group is of no use.
///
/// - Parameter carrier: Has every object that `keyPackage` references. The library would accept a
///   KeyPackage whose init key is missing.
private func checkRules(
	of keyPackage: MLS.Slim.KeyPackage, with carrier: MLS.Slim.LargeObjectCarrier
) throws {
	_ = try MLS.Slim.Group.create(
		sessionProvider, groupID: Data(), keyPackage: keyPackage, carrier: carrier,
		leafSecretKey: .init(Data(count: 96)), epochSecret: .init(bytes: Data(count: 48)),
		// The range of the lifetime is the caller's to check, against no clock.
		lifetimeCheck: .unchecked)
}

extension SlimKeyPackageRef {
	/// Computes the reference to a KeyPackage that is encoded as in a `KeyPackageRecord`.
	///
	/// Throws if it is malformed or of a ciphersuite that no session uses. Nothing else about it is
	/// checked.
	public init(keyPackage: Data) throws {
		try self.init(MLS.Slim.KeyPackage(published: keyPackage))
	}

	/// Computes the reference to a KeyPackage of the session's ciphersuite.
	init(_ keyPackage: MLS.Slim.KeyPackage) throws {
		self.init(
			try MLS.Slim.KeyPackageRef.compute(for: keyPackage, using: sessionProvider)
				.value)
	}
}

extension MLS.Slim.KeyPackage {
	/// Decodes a KeyPackage of the session's ciphersuite that is encoded as in a
	/// `KeyPackageRecord`: "standalone KeyPackage publication MUST use the mls_slim_key_package wire
	/// format" (draft-robert-mls-slim-01 section 7).
	fileprivate init(published encoded: Data) throws {
		let message = try MLS.Slim.Message(mlsEncoded: encoded)
		guard case .keyPackage(let keyPackage) = message else {
			throw MLS.WireError.unknownWireFormat(message.wireFormat)
		}
		guard keyPackage.outerKeyPackage.cipherSuite == sessionProvider.cipherSuite else {
			throw MLS.WireError.cipherSuiteMismatch
		}
		self = keyPackage
	}
}

extension MLS.Slim.LargeObjectCarrier {
	/// Creates a carrier with the five objects that `keyPackage` references, or returns `nil` if one
	/// is missing from `objects`.
	///
	/// Entries of `objects` that it doesn't reference are ignored.
	init?(_ objects: [Data], referencedBy keyPackage: MLS.Slim.KeyPackage) {
		let leaf = keyPackage.leafNode
		guard let initKey = objects.first(keyPackage.outerKeyPackage.initKeyRef),
			let encryptionKey = objects.first(leaf.encryptionKeyRef),
			let signatureKey = objects.first(leaf.signatureKeyRef),
			let credential = objects.first(leaf.credentialRef),
			let signature = objects.first(leaf.signatureRef)
		else { return nil }
		self.init(
			hpkePublicKeys: [initKey, encryptionKey],
			signaturePublicKeys: [signatureKey], credentials: [credential],
			signatures: [signature])
	}
}

extension [Data] {
	/// Returns the object that `reference` names. An entry doesn't say of what type it is, but the
	/// hash does.
	fileprivate func first<Object>(_ reference: MLS.Slim.Ref<Object>) -> Object? {
		lazy.compactMap { try? Object(mlsEncoded: $0) }.first {
			(try? .compute(for: $0, using: sessionProvider)) == reference
		}
	}
}

extension MLS.Credential {
	/// The `credential_type`, and the content of the vector that follows it.
	fileprivate var typeAndContent: (type: UInt16, content: Data) {
		switch self {
		case .basic(let identity): (MLS.CredentialType(.basic).rawValue, identity)
		case .other(let type, let data): (type.rawValue, data)
		}
	}
}
