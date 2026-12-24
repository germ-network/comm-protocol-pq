import Crypto
import Foundation
import MLSCodec
import MLSCrypto
import MLSProfileSlim
import Testing

@testable import CommProtocol
@testable import CommProtocolMLS

/// KeyPackages here are made with SlimMLS directly, so that each can break one rule.
struct KeyPackageValidatorTests {
	/// A KeyPackage and what it references.
	private struct Sample {
		var keyPackage: MLS.Slim.KeyPackage
		let carrier: MLS.Slim.LargeObjectCarrier
		let credential: Data

		/// The KeyPackage as a record carries it.
		var encoded: Data {
			get throws { try MLS.Slim.Message.keyPackage(keyPackage).mlsEncoded() }
		}

		var objects: [Data] { get throws { try carrier.objects } }
	}

	private let provider: any MLS.CipherSuiteProvider
	private let identityKey: IdentitySigningKey
	private let descriptor: IdentityDescriptor

	init() throws {
		provider = try #require(
			SwiftCryptoProvider().cipherSuiteProvider(for: .mlkem768Aes256Mldsa65))
		identityKey = try #require(
			IdentitySigningKey(
				suite: .suite1, scheme: .mldsa65,
				seed: Data(repeating: 1, count: 32)))
		let did = try #require(DID("did:plc:ewvi7nxzyoun6zhxrhs64oiz"))
		descriptor = try #require(
			IdentityDescriptor(
				key: identityKey.verifyingKey, claim: .atproto(did), lineage: nil,
				depth: 0, authority: nil))
	}

	/// Returns a KeyPackage that a session can use, except for what the arguments change.
	///
	/// - Parameter signer: The key that signs, if it isn't the leaf's.
	private func sample(
		versions: [MLS.ProtocolVersion] = [.mls10],
		cipherSuites: [MLS.CipherSuite] = [.mlkem768Aes256Mldsa65],
		extensions: [MLS.ExtensionType] = [MLS.Slim.Draft01.ExtensionType.slimMLS],
		proposals: [MLS.ProposalType] = [],
		credentials: [MLS.CredentialType] = [.init(rawValue: 0xF001)],
		lifetime: MLS.Lifetime = .init(notBefore: 0, notAfter: .max),
		leafExtensions: [MLS.Extension] = [], outerExtensions: [MLS.Extension] = [],
		initKey: Data? = nil, encryptionKey: Data? = nil,
		signer: MLDSA65.PrivateKey? = nil
	) throws -> Sample {
		let leafKey = try MLDSA65.PrivateKey()
		let leafPublicKey = leafKey.publicKey.rawRepresentation
		let secretKey = try MLS.SignatureSecretKey((signer ?? leafKey).seedRepresentation)
		let credential = try StrictCBOR.encode(
			#require(
				try LeafCredential(
					leafKey: leafPublicKey, leafKeyScheme: 0x0905,
					context: .prejoin, descriptor: descriptor,
					identityKey: identityKey)))
		let made = try MLS.Slim.KeyPackage.makeBatch(
			[
				.init(
					initKey: try initKey.map(MLS.HpkePublicKey.init)
						?? provider.hpkeGenerateKeyPair().1,
					encryptionKey: try encryptionKey.map(
						MLS.HpkePublicKey.init)
						?? provider.hpkeGenerateKeyPair().1,
					lifetime: lifetime,
					capabilities: .init(
						versions: versions, cipherSuites: cipherSuites,
						extensions: extensions, proposals: proposals,
						credentials: credentials),
					leafExtensions: leafExtensions,
					outerExtensions: outerExtensions)
			],
			signatureKey: .init(leafPublicKey),
			credential: .other(type: .init(rawValue: 0xF001), data: credential),
			sign: {
				try provider.sign(privateKey: secretKey, content: $0.signContent)
			}, using: provider)
		return Sample(
			keyPackage: made.keyPackages[0], carrier: made.carrier,
			credential: credential)
	}

	private func contents(
		of sample: Sample, objects: [Data]? = nil
	) throws -> KeyPackageContents? {
		KeyPackageValidator().validatedContents(
			of: try sample.encoded, resolvingFrom: try objects ?? sample.objects)
	}

	@Test(
		"A valid KeyPackage's contents are what its maker put in, whatever the order of its objects"
	)
	func readsContents() throws {
		let sample = try sample(
			credentials: [.init(rawValue: 0xF002), .init(rawValue: 0xF001)],
			lifetime: .init(notBefore: 5, notAfter: 9))
		let objects = try sample.objects
		for objects in [objects, objects.reversed()] {
			let contents = try #require(try contents(of: sample, objects: objects))
			#expect(
				contents.reference
					== (try SlimKeyPackageRef(keyPackage: sample.encoded)))
			#expect(contents.cipherSuite == 0x0021)
			#expect(contents.notBefore == 5)
			#expect(contents.notAfter == 9)
			#expect(contents.supportedCredentialTypes == [0xF001, 0xF002])
			#expect(contents.credentialType == 0xF001)
			#expect(contents.credential == sample.credential)
			#expect(contents.leafKey == sample.carrier.signaturePublicKeys[0].data)
		}
	}

	@Test(
		"A KeyPackage with a missing or an altered object isn't valid, whichever of the five it is"
	)
	func needsEveryObject() throws {
		let sample = try sample()
		let objects = try sample.objects
		#expect(objects.count == 5)
		#expect(try contents(of: sample) != nil)
		for index in objects.indices {
			var missing = objects
			missing.remove(at: index)
			#expect(try contents(of: sample, objects: missing) == nil, "\(index)")

			var altered = objects
			altered[index][altered[index].count - 1] ^= 1
			#expect(try contents(of: sample, objects: altered) == nil, "\(index)")
		}
	}

	@Test("Objects that the KeyPackage doesn't reference change nothing")
	func ignoresOtherObjects() throws {
		let sample = try sample()
		let objects = try sample.objects
		let others = try self.sample().objects + [Data(), Data("object".utf8)]
		let contents = try #require(
			try contents(of: sample, objects: others + objects + objects + others))
		#expect(contents.credential == sample.credential)
		#expect(contents.leafKey == sample.carrier.signaturePublicKeys[0].data)
	}

	@Test("A KeyPackage that isn't in the wire format of a published one isn't valid")
	func needsPublishedWireFormat() throws {
		let sample = try sample()
		let objects = try sample.objects
		let message = try sample.encoded
		// The version, the wire format, and the KeyPackage.
		let keyPackage = try sample.keyPackage.mlsEncoded()
		#expect(message.dropFirst(4) == keyPackage)
		var withOtherFormat = message
		// `mls_key_package`, for a KeyPackage of RFC 9420.
		withOtherFormat.replaceSubrange(2..<4, with: [0, 5])

		for (fault, encoded) in [
			"not a message": keyPackage, "other wire format": withOtherFormat,
			"more after it": message + [0], "cut off": message.dropLast(),
			"empty": Data(),
		] {
			#expect(
				KeyPackageValidator().validatedContents(
					of: encoded, resolvingFrom: objects) == nil, "\(fault)")
			#expect(throws: (any Error).self, "\(fault)") {
				try SlimKeyPackageRef(keyPackage: encoded)
			}
		}
	}

	@Test(
		"A KeyPackage isn't valid if another key signed it, or if its leaf or its outer fields changed since"
	)
	func needsSignature() throws {
		#expect(try contents(of: sample(signer: .init())) == nil)

		let sample = try sample()
		let leaf = sample.keyPackage.leafNode
		var changedLeaf = sample
		changedLeaf.keyPackage.leafNode = try .init(
			tbs: .init(
				encryptionKeyRef: leaf.encryptionKeyRef,
				signatureKeyRef: leaf.signatureKeyRef,
				credentialRef: leaf.credentialRef, capabilities: leaf.capabilities,
				source: .keyPackage(.init(notBefore: 0, notAfter: .max - 1)),
				extensions: leaf.extensions, placement: .keyPackage),
			signatureRef: leaf.signatureRef, proof: leaf.proof)
		#expect(try contents(of: changedLeaf) == nil)

		var changedExtensions = sample
		changedExtensions.keyPackage.outerKeyPackage.extensions.append(
			.init(type: .init(rawValue: 0xF000), data: Data()))
		#expect(try contents(of: changedExtensions) == nil)

		let otherKey = try provider.hpkeGenerateKeyPair().1
		var changedInitKey = sample
		changedInitKey.keyPackage.outerKeyPackage.initKeyRef = try .compute(
			for: otherKey, using: provider)
		#expect(
			try contents(
				of: changedInitKey,
				objects: sample.objects + [otherKey.mlsEncoded()])
				== nil)
	}

	@Test(
		"A KeyPackage isn't valid unless its leaf supports MLS 1.0, the session's ciphersuite, SlimMLS and its own credential type"
	)
	func needsSessionCapabilities() throws {
		#expect(try contents(of: sample()) != nil)
		#expect(try contents(of: sample(versions: [.init(id: 2)])) == nil)
		#expect(try contents(of: sample(cipherSuites: [.curve25519Aes128])) == nil)
		#expect(try contents(of: sample(extensions: [])) == nil)
		#expect(try contents(of: sample(credentials: [.init(rawValue: 0xF002)])) == nil)
	}

	@Test(
		"A limited lifetime is reported whatever the time, and leaves the KeyPackage no use for a session"
	)
	func reportsLifetime() throws {
		#expect(try contents(of: sample())?.prejoinCredential != nil)
		for lifetime: (UInt64, UInt64) in [(0, 1), (.max - 1, .max), (0, .max - 1)] {
			let contents = try #require(
				try contents(
					of: sample(
						lifetime: .init(
							notBefore: lifetime.0, notAfter: lifetime.1)
					)))
			#expect((contents.notBefore, contents.notAfter) == lifetime)
			#expect(contents.prejoinCredential == nil)
		}
	}

	@Test("A KeyPackage of another ciphersuite isn't valid")
	func needsSessionCipherSuite() throws {
		let provider = try #require(
			SwiftCryptoProvider().cipherSuiteProvider(for: .curve25519Aes128))
		let leafKey = Curve25519.Signing.PrivateKey()
		let secretKey = try MLS.SignatureSecretKey(leafKey.rawRepresentation)
		let made = try MLS.Slim.KeyPackage.makeBatch(
			[
				.init(
					initKey: provider.hpkeGenerateKeyPair().1,
					encryptionKey: provider.hpkeGenerateKeyPair().1,
					lifetime: .init(notBefore: 0, notAfter: .max),
					capabilities: .init(
						versions: [.mls10],
						cipherSuites: [
							.curve25519Aes128, .mlkem768Aes256Mldsa65,
						],
						extensions: [
							MLS.Slim.Draft01.ExtensionType.slimMLS
						], proposals: [], credentials: [.init(.basic)]))
			],
			signatureKey: .init(leafKey.publicKey.rawRepresentation),
			credential: .basic(identity: Data()),
			sign: {
				try provider.sign(privateKey: secretKey, content: $0.signContent)
			}, using: provider)
		let sample = Sample(
			keyPackage: made.keyPackages[0], carrier: made.carrier, credential: Data())
		#expect(try contents(of: sample) == nil)
		#expect(throws: (any Error).self) {
			try SlimKeyPackageRef(keyPackage: sample.encoded)
		}
	}

	@Test("A KeyPackage with a malformed HPKE key isn't valid, though the key matches its hash")
	func needsWellFormedKeys() throws {
		let tooShort = Data([1, 2, 3])
		// Of the right length, but its coefficients are over the modulus of ML-KEM.
		let outOfRange = Data(repeating: 0xFF, count: 1184)
		for key in [tooShort, outOfRange] {
			#expect(try contents(of: sample(initKey: key)) == nil)
			#expect(try contents(of: sample(encryptionKey: key)) == nil)
		}
	}

	@Test("A KeyPackage above the size limit isn't valid, though nothing else is wrong with it")
	func limitsSize() throws {
		func sample(paddedTo size: Int) throws -> Sample {
			func padded(by count: Int) throws -> Sample {
				try self.sample(outerExtensions: [
					.init(
						type: .init(rawValue: 0xF0F0),
						data: Data(count: count))
				])
			}
			// With this much, every length before the padding has its final size.
			let start = 2000
			return try padded(by: start + size - padded(by: start).encoded.count)
		}
		let largest = try sample(paddedTo: 4096)
		#expect(try largest.encoded.count == 4096)
		#expect(try contents(of: largest) != nil)
		let tooLarge = try sample(paddedTo: 4097)
		#expect(try tooLarge.encoded.count == 4097)
		#expect(try contents(of: tooLarge) == nil)
	}

	@Test("A KeyPackage isn't valid with more or larger objects than a record can have")
	func limitsObjects() throws {
		let sample = try sample()
		let objects = try sample.objects
		func isValid(with others: [Data]) throws -> Bool {
			try contents(of: sample, objects: objects + others) != nil
		}
		let empty = [Data](repeating: Data(), count: 28)
		#expect(try isValid(with: Array(empty.dropLast())))
		#expect(try !isValid(with: empty))
		#expect(try isValid(with: [Data(count: 65536)]))
		#expect(try !isValid(with: [Data(count: 65537)]))
	}

	@Test("Unknown capabilities and extensions don't make a KeyPackage invalid")
	func ignoresUnknownValues() throws {
		let unknown: UInt16 = 0x0A0A
		let unknownExtension = MLS.Extension(
			type: .init(rawValue: unknown), data: Data("unknown".utf8))
		let sample = try sample(
			versions: [.init(id: unknown), .mls10],
			cipherSuites: [.init(id: unknown), .mlkem768Aes256Mldsa65],
			extensions: [
				.init(rawValue: unknown), MLS.Slim.Draft01.ExtensionType.slimMLS,
			],
			proposals: [.init(rawValue: unknown)],
			credentials: [.init(rawValue: unknown), .init(rawValue: 0xF001)],
			leafExtensions: [unknownExtension], outerExtensions: [unknownExtension])
		#expect(try contents(of: sample)?.prejoinCredential != nil)
	}

	@Test("The reference is the hash that SlimMLS defines, and needs no objects")
	func computesReference() throws {
		let sample = try sample()
		let label = Data("MLS 1.0 SlimMLS KeyPackage Reference".utf8)
		let value = try sample.keyPackage.mlsEncoded()
		// The lengths of the variable-length vectors of RFC 9420 section 2.1.2: one byte, and two
		// that start with the bits 01.
		#expect(label.count < 64)
		#expect((64..<16384).contains(value.count))
		let input =
			[UInt8(label.count)] + label
			+ [0x40 | UInt8(value.count >> 8), UInt8(value.count & 0xFF)] + value
		let expected = SlimKeyPackageRef(Data(SHA384.hash(data: input)))
		#expect(try SlimKeyPackageRef(keyPackage: sample.encoded) == expected)
		#expect(try contents(of: sample)?.reference == expected)
	}
}
