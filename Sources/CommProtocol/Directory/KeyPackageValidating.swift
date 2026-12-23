import Foundation

/// Checks SlimMLS KeyPackages by the rules of MLS, for a reader of the key directory.
public protocol KeyPackageValidating {
	/// Returns what an encoded KeyPackage says, or `nil` unless it is valid by [RFC9420] and
	/// [SLIM] and every reference in it resolves from `objects`.
	///
	/// Support for the extensions that SlimMLS needs is part of that. The caller checks what this
	/// protocol adds: the range of the lifetime, the ciphersuite and the leaf credential.
	func validatedContents(
		of keyPackage: Data, resolvingFrom objects: [Data]
	) -> KeyPackageContents?
}

/// What a valid KeyPackage says, as far as the key directory asks.
///
/// All of it is fixed by `reference`, which hashes the KeyPackage and so the references in it.
public struct KeyPackageContents: Sendable {
	/// The reference to the KeyPackage.
	let reference: SlimKeyPackageRef
	/// The MLS ciphersuite.
	let cipherSuite: UInt16
	/// The start of the leaf's `lifetime`.
	let notBefore: UInt64
	/// The end of the leaf's `lifetime`.
	let notAfter: UInt64
	/// The `credentials` in the leaf's capabilities.
	let supportedCredentialTypes: Set<UInt16>
	/// The `credential_type` of the leaf's credential.
	let credentialType: UInt16
	/// The content of the credential's `leaf_credential<V>`, without the length before it.
	let credential: Data
	/// The leaf's `signature_key`.
	let leafKey: Data

	/// Creates the contents from a KeyPackage that the caller has validated.
	package init(
		reference: SlimKeyPackageRef, cipherSuite: UInt16, notBefore: UInt64,
		notAfter: UInt64, supportedCredentialTypes: Set<UInt16>, credentialType: UInt16,
		credential: Data, leafKey: Data
	) {
		self.reference = reference
		self.cipherSuite = cipherSuite
		self.notBefore = notBefore
		self.notAfter = notAfter
		self.supportedCredentialTypes = supportedCredentialTypes
		self.credentialType = credentialType
		self.credential = credential
		self.leafKey = leafKey
	}
}

/// `MLS_192_MLKEM768_AES256GCM_SHA384_MLDSA65`, the only ciphersuite of spec section 8.3.
private let sessionCipherSuite: UInt16 = 0x0021

extension KeyPackageContents {
	/// The leaf's credential, or `nil` unless a session can use the KeyPackage: its lifetime is
	/// unlimited, its ciphersuite is a session's, and the credential is well formed, in the
	/// `prejoin` context, for a leaf key of that ciphersuite, and of the type of its suite, which
	/// the leaf supports.
	///
	/// Which descriptor the credential names, and whether its key signed it, is not checked.
	var prejoinCredential: LeafCredential? {
		guard notBefore == 0, notAfter == .max, cipherSuite == sessionCipherSuite,
			let credential = try? StrictCBOR.decodeCanonical(
				LeafCredential.self, from: credential),
			credential.context == .prejoin,
			// The ciphersuite sets the algorithm of the leaf key.
			credential.leafKeyScheme == SignatureScheme.mldsa65.rawValue,
			credentialType == credential.descriptor.suite.credentialType,
			supportedCredentialTypes.contains(credentialType)
		else { return nil }
		return credential
	}
}

extension IdentityDescriptor {
	/// Returns the credential for the leaf of a KeyPackage whose `signature_key` is `leafKey`: its
	/// `credential_type` and the content of its `leaf_credential<V>`. Returns `nil` if `signingKey`
	/// is not this descriptor's key or is of suite 0.
	package func prejoinCredential(
		for leafKey: Data, signedBy signingKey: IdentitySigningKey
	) throws -> (type: UInt16, content: Data)? {
		guard let type = key.suite.credentialType,
			let credential = try LeafCredential(
				leafKey: leafKey, leafKeyScheme: SignatureScheme.mldsa65.rawValue,
				context: .prejoin, descriptor: self, identityKey: signingKey)
		else { return nil }
		return (type, try StrictCBOR.encode(credential))
	}
}
