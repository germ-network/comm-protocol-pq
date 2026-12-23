import Foundation
import Testing

@testable import CommProtocol

/// The large object that every sample KeyPackage references.
private let sampleObject = Data("object".utf8)

extension Identity {
	/// Returns this identity's key record as read from its repository.
	///
	/// - Parameter revision: The last digit of the commit's TID, from 2 to 7.
	func keyRecord(
		through hops: [SuccessionHop] = [], counter: UInt64 = 1, at revision: Int
	) throws -> VerifiedRecord<CurrentKeyRecord> {
		VerifiedRecord(
			try CurrentKeyRecord(
				descriptor: descriptor, hops: hops, counter: counter, signedBy: key),
			in: descriptor.claim.did, at: .currentKey(.suite1),
			cid: "key record \(counter)", revision: "3l2222222222\(revision)")
	}

	/// Returns this identity as its owner uses it, once it has read the key record that names it.
	func published() throws -> OwnIdentity {
		let reading = KeyRecordReading(
			of: descriptor.claim.did, from: [try keyRecord(at: 2)], comparedWith: nil)
		return try #require(
			reading?.usablePin.flatMap { OwnIdentity(signingKey: key, pin: $0) })
	}

	/// Returns this identity's leaf credential, encoded.
	func leafCredential(
		in context: CredentialContext = .prejoin, scheme: UInt16 = 0x0905,
		for leafKey: Data = Data("leaf key".utf8)
	) throws -> Data {
		try StrictCBOR.encode(
			try #require(
				try LeafCredential(
					leafKey: leafKey, leafKeyScheme: scheme, context: context,
					descriptor: descriptor, identityKey: key)))
	}

	/// Returns a leaf credential that names `descriptor`, but that this identity signed, encoded.
	func forgedLeafCredential(naming descriptor: IdentityDescriptor) throws -> Data {
		let signature = try key.signature(
			under: .leafCredential,
			over: LeafCredential.signatureInputs(
				descriptor: descriptor.reference, context: .prejoin,
				leafKeyScheme: 0x0905, leafKey: Data("leaf key".utf8)))
		let encoded = CBORItem.sortedMap([
			1: .bytes(descriptor.reference.bytes), 2: [3, .bytes(Data())], 3: 0x0905,
			4: .bytes(signature),
		]).encoding
		// Otherwise it would be refused for its encoding.
		_ = try StrictCBOR.decodeCanonical(LeafCredential.self, from: encoded)
		return encoded
	}

	/// Returns the contents of a KeyPackage that is this identity's, except for what the
	/// arguments change.
	///
	/// - Parameter name: Gives the KeyPackage its reference, and its encoding here.
	func keyPackage(
		_ name: String, cipherSuite: UInt16 = 0x0021, notBefore: UInt64 = 0,
		notAfter: UInt64 = .max, supporting credentialTypes: Set<UInt16> = [0xF001],
		credentialType: UInt16 = 0xF001, credential: Data? = nil
	) throws -> KeyPackageContents {
		KeyPackageContents(
			reference: SlimKeyPackageRef(Data(name.utf8)), cipherSuite: cipherSuite,
			notBefore: notBefore, notAfter: notAfter,
			supportedCredentialTypes: credentialTypes, credentialType: credentialType,
			credential: try credential ?? leafCredential(),
			leafKey: Data("leaf key".utf8))
	}

	/// Returns a record that publishes `keyPackage`, well signed by this identity whatever the
	/// other arguments are.
	///
	/// - Parameters:
	///   - versions: Those above 1 get an empty signature, as one that this library doesn't know.
	///   - revision: The last digit of the commit's TID, from 2 to 7.
	func keyPackageRecord(
		of keyPackage: KeyPackageContents, objects: [Data] = [sampleObject],
		relay: String = "relay.example.com", counter: UInt64 = 1,
		versions: [UInt16] = [1], in repository: DID = aliceDID,
		at path: RecordPath = .keyPackage(.suite1), cid: String? = nil, revision: Int = 2
	) throws -> VerifiedRecord<KeyPackageRecord> {
		var signatures = Dictionary(uniqueKeysWithValues: versions.map { ($0, Data()) })
		signatures[1] = try key.signature(
			under: .keyPackageRecord,
			over: KeyPackageRecord.signatureInputs(
				versions: versions, descriptor: descriptor,
				reference: keyPackage.reference, relay: relay, counter: counter,
				repository: repository))
		return VerifiedRecord(
			KeyPackageRecord(
				keyPackage: keyPackage.reference.bytes, objects: objects,
				relay: relay, counter: counter, signatures: signatures),
			in: repository, at: path, cid: cid ?? "KeyPackage record \(counter)",
			revision: "3l2222222222\(revision)")
	}
}

extension VerifiedRecord {
	/// Returns this record with other fields, read from the same place.
	func with(_ record: Record) -> Self {
		Self(record, in: repository, at: path, cid: cid, revision: revision)
	}
}

/// Knows which KeyPackages MLS finds valid, and what they say.
struct SampleKeyPackages: KeyPackageValidating {
	private let contents: [Data: KeyPackageContents]

	init(_ valid: KeyPackageContents...) {
		self.init(valid)
	}

	init(_ valid: [KeyPackageContents]) {
		contents = Dictionary(
			uniqueKeysWithValues: valid.map { ($0.reference.bytes, $0) })
	}

	func validatedContents(
		of keyPackage: Data, resolvingFrom objects: [Data]
	) -> KeyPackageContents? {
		objects.contains(sampleObject) ? contents[keyPackage] : nil
	}

	/// Returns what the KeyPackage named by `reference` says, as its owner knows it.
	func contents(of reference: SlimKeyPackageRef) -> KeyPackageContents? {
		contents[reference.bytes]
	}
}

extension KeyRecordReading {
	var acceptedPin: Pin? {
		if case .accepted(let pin) = self { pin } else { nil }
	}
}
