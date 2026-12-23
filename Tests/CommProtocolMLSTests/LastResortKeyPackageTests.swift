import CommProtocol
import Crypto
import Foundation
import MLSCodec
import MLSCrypto
import MLSProfileSlim
import Testing

@testable import CommProtocolMLS

/// Uses no internal declaration of `CommProtocol`, as the session scheme can't either.
struct LastResortKeyPackageTests {
	/// An account that publishes its identity key and KeyPackages.
	private struct Owner {
		let key: IdentitySigningKey
		let descriptor: IdentityDescriptor

		init(_ did: String = "did:plc:ewvi7nxzyoun6zhxrhs64oiz", seed: UInt8) throws {
			key = try #require(
				IdentitySigningKey(
					suite: .suite1, scheme: .mldsa65,
					seed: Data(repeating: seed, count: 32)))
			let did = try #require(DID(did))
			descriptor = try #require(
				IdentityDescriptor(
					key: key.verifyingKey, claim: .atproto(did), lineage: nil,
					depth: 0, authority: nil))
		}

		var did: DID {
			switch descriptor.claim {
			case .atproto(let did): did
			}
		}

		func makeKeyPackage() throws -> (
			publication: KeyPackagePublication, ownKeyPackage: OwnKeyPackage
		) {
			try #require(
				try KeyPackagePublication.makeLastResort(
					relay: "relay.example.com", descriptor: descriptor,
					signingKey: key))
		}

		/// Returns the first records of this account.
		func firstWrite(of publication: KeyPackagePublication) throws -> RecordWritePlan {
			try RecordWritePlan(
				publishing: #require(
					IdentityPublication(keyPackage: publication, hops: [])),
				over: PublishedRecords(omitsNewerRecords: false),
				counters: RecordCounters(),
				keyPackageReference: SlimKeyPackageRef.init(keyPackage:))
		}

		/// Returns what a reader that has no pin finds in the key record of `plan`.
		func reading(of plan: RecordWritePlan) throws -> KeyRecordReading {
			let record = VerifiedRecord(
				try #require(plan.currentKey), in: did, at: .currentKey(.suite1),
				cid: "key record", revision: "3l22222222222")
			return try #require(
				KeyRecordReading(of: did, from: [record], comparedWith: nil))
		}

		func keyPackageRecord(in plan: RecordWritePlan) -> VerifiedRecord<KeyPackageRecord>
		{
			VerifiedRecord(
				plan.keyPackage, in: did, at: .keyPackage(.suite1),
				cid: "KeyPackage record \(plan.keyPackage.counter)",
				revision: "3l22222222222")
		}
	}

	/// The values that RFC 9420 section 13.5 reserves.
	private static let greaseValues: Set<UInt16> = [
		0x0A0A, 0x1A1A, 0x2A2A, 0x3A3A, 0x4A4A, 0x5A5A, 0x6A6A, 0x7A7A, 0x8A8A, 0x9A9A,
		0xAAAA, 0xBABA, 0xCACA, 0xDADA, 0xEAEA,
	]

	private let alice: Owner
	private let bob: Owner
	private let provider: any MLS.CipherSuiteProvider

	init() throws {
		alice = try Owner(seed: 1)
		bob = try Owner("did:plc:ragtjsm2j2vknwkz3zp4oxrd", seed: 2)
		provider = try #require(
			SwiftCryptoProvider().cipherSuiteProvider(for: .mlkem768Aes256Mldsa65))
	}

	/// Returns the KeyPackage that a reader finds for `owner`, and what `owner` stored to join with
	/// it.
	private func publish(
		_ owner: Owner
	) throws -> (record: KeyPackageRecord, stored: OwnKeyPackage) {
		let made = try owner.makeKeyPackage()
		let plan = try owner.firstWrite(of: made.publication)
		var reading = try owner.reading(of: plan)
		let read = reading.pinKeyPackage(
			from: [owner.keyPackageRecord(in: plan)],
			validatedBy: KeyPackageValidator())
		return (
			try #require(read).record,
			try JSONDecoder().decode(
				OwnKeyPackage.self, from: JSONEncoder().encode(made.ownKeyPackage))
		)
	}

	/// A member's state in a group with one other.
	private struct Member {
		let group: MLS.Slim.Group
		let own: OwnKeyPackage
		/// The objects of both leaves.
		let carrier: MLS.Slim.LargeObjectCarrier
	}

	/// Reading `sent.welcome` where `sent` is consumed later crashes the optimizer of Swift 6.4.2.
	private func welcome(
		of sent: borrowing MLS.Slim.SentCommit
	) -> MLS.Slim.SentWelcome? {
		sent.welcome
	}

	/// Returns a group that Alice founds with Bob's published KeyPackage, as she has it and as Bob
	/// joins it.
	private func foundGroup() throws -> (alice: Member, bob: Member) {
		let (aliceRecord, aliceStored) = try publish(alice)
		let (bobRecord, bobStored) = try publish(bob)

		func carrier(
			_ keyPackage: Data, _ objects: [Data]
		) throws -> MLS.Slim.LargeObjectCarrier {
			try #require(
				try MLS.Slim.LargeObjectCarrier(
					objects, referencedBy: .init(published: keyPackage)))
		}
		let required = MLS.Extension(
			type: .init(.requiredCapabilities),
			data: try MLS.RequiredCapabilities(
				credentialTypes: [.init(rawValue: 0xF001)]
			).mlsEncoded())
		let founded = try MLS.Slim.Group.create(
			provider, groupID: Data("group".utf8),
			keyPackage: .init(published: aliceStored.keyPackage),
			carrier: carrier(aliceStored.keyPackage, aliceStored.objects),
			leafSecretKey: .init(aliceStored.encryptionKey), extensions: [required],
			epochSecret: .init(bytes: provider.randomBytes(48)),
			lifetimeCheck: .unchecked)
		let bobCarrier = try carrier(bobRecord.keyPackage, bobRecord.objects)
		let sent = try founded.committing(
			provider,
			proposals: [.proposal(.add(.init(published: bobRecord.keyPackage)))],
			carrier: bobCarrier, sign: sign(with: aliceStored.signatureKey),
			randomness: nil, lifetimeCheck: .unchecked
		).takeOutput()
		let sentWelcome = self.welcome(of: sent)
		let welcome = try #require(sentWelcome)
		let added = try sent.takePending().apply(onto: founded).group

		let joined = try MLS.Slim.Group.joining(
			provider, welcome: welcome.message,
			carrier: carrier(aliceRecord.keyPackage, aliceRecord.objects)
				+ carrier(bobStored.keyPackage, bobStored.objects),
			keyPackage: .init(published: bobStored.keyPackage),
			initSecretKey: .init(bobStored.initKey),
			leafSecretKey: .init(bobStored.encryptionKey))
		let both =
			try carrier(aliceRecord.keyPackage, aliceRecord.objects) + bobCarrier
		return (
			Member(group: added, own: aliceStored, carrier: both),
			Member(group: joined, own: bobStored, carrier: both)
		)
	}

	private func sign(with seed: Data) -> (MLS.SigningRequest) throws -> Data {
		{ request in
			try provider.sign(privateKey: .init(seed), content: request.signContent)
		}
	}

	/// Returns whether `receiver` accepts a commit of `sender` with an UpdatePath.
	private func canCommit(
		_ sender: Member, to receiver: Member, sign: MLS.SigningClosure,
		newIdentity: MLS.NewSigningIdentity? = nil
	) throws -> Bool {
		let sent = try sender.group.committing(
			provider, carrier: sender.carrier, sign: sign,
			randomness: .generate(provider), lifetimeCheck: .unchecked,
			newIdentity: newIdentity
		).takeOutput()
		let received = try receiver.group.validating(
			provider, commit: sent.message, carrier: receiver.carrier + sent.carrier,
			lifetimeCheck: .unchecked
		).takeOutput()
		switch consume received {
		case .pending(let pending):
			let context = pending.newContext
			return context == sent.pending.newContext
		case .rejected: return false
		case .unresolved: return false
		}
	}

	@Test("A KeyPackage made here is published, read back from its record and pinned")
	func passesTheDirectory() throws {
		let made = try alice.makeKeyPackage()
		let plan = try alice.firstWrite(of: made.publication)
		#expect(plan.keyPackage.keyPackage == made.ownKeyPackage.keyPackage)
		#expect(plan.keyPackage.objects == made.ownKeyPackage.objects)
		// A reader ignores entries that nothing references, so it wouldn't notice a private key.
		#expect(plan.keyPackage.objects.count == 5)

		let before = try alice.reading(of: plan)
		var after = before
		let read = after.pinKeyPackage(
			from: [alice.keyPackageRecord(in: plan)],
			validatedBy: KeyPackageValidator())
		#expect(read?.record == plan.keyPackage)
		#expect(read?.relay == "relay.example.com")
		#expect(after != before)
	}

	@Test(
		"A replacement is read in place of the KeyPackage before it, and shares no key with it"
	)
	func replacesKeyPackage() throws {
		let first = try alice.makeKeyPackage()
		let second = try alice.makeKeyPackage()
		let firstPlan = try alice.firstWrite(of: first.publication)
		let secondPlan = try RecordWritePlan(
			publishing: second.publication,
			over: PublishedRecords(
				currentKeys: [.suite1: #require(firstPlan.currentKey)],
				keyPackages: [.suite1: firstPlan.keyPackage],
				omitsNewerRecords: false),
			// The counter comes from the published record, whose reference is computed here.
			counters: RecordCounters(),
			keyPackageReference: SlimKeyPackageRef.init(keyPackage:))
		#expect(secondPlan.keyPackage.counter == firstPlan.keyPackage.counter + 1)

		let records = [firstPlan, secondPlan].map(alice.keyPackageRecord)
		var reading = try alice.reading(of: firstPlan)
		let validator = KeyPackageValidator()
		let read = [[records[0]], records, [records[0]]].map {
			reading.pinKeyPackage(from: $0, validatedBy: validator)?.record
		}
		#expect(read == [firstPlan.keyPackage, secondPlan.keyPackage, nil])

		let (old, new) = (first.ownKeyPackage, second.ownKeyPackage)
		#expect(Set(old.objects).isDisjoint(with: new.objects))
		#expect(old.initKey != new.initKey)
		#expect(old.encryptionKey != new.encryptionKey)
		#expect(old.signatureKey != new.signatureKey)
	}

	@Test("A reader refuses a KeyPackage whose credential another identity key signed")
	func refusesOtherIdentity() throws {
		let other = try Owner(seed: 9)
		for (maker, isUsable) in [(alice, true), (other, false)] {
			let made = try maker.makeKeyPackage().ownKeyPackage
			let publication = try #require(
				KeyPackagePublication(
					keyPackage: made.keyPackage, objects: made.objects,
					relay: "relay.example.com", descriptor: alice.descriptor,
					signingKey: alice.key))
			let plan = try alice.firstWrite(of: publication)
			var reading = try alice.reading(of: plan)
			let read = reading.pinKeyPackage(
				from: [alice.keyPackageRecord(in: plan)],
				validatedBy: KeyPackageValidator())
			#expect((read != nil) == isUsable)
		}
	}

	@Test(
		"The credential is encoded as the spec's struct, with the credential type of its suite"
	)
	func encodesCredential() throws {
		let made = try alice.makeKeyPackage().ownKeyPackage
		// Each other object starts with a length, and none is that long.
		let credential = try #require(made.objects.first { $0.starts(with: [0xF0, 0x01]) })
		let reference = alice.descriptor.reference.bytes
		let signatureLength = 3309
		// {1: descriptor, 2: [3, h''], 3: 0x0905, 4: signature}
		let start =
			Data([0xA4, 0x01, 0x58, UInt8(reference.count)]) + reference
			+ Data([0x02, 0x82, 0x03, 0x40, 0x03, 0x19, 0x09, 0x05, 0x04, 0x59])
			+ Data([UInt8(signatureLength >> 8), UInt8(signatureLength & 0xFF)])
		let length = start.count + signatureLength
		#expect(
			credential.starts(
				with: [
					0xF0, 0x01, 0x40 | UInt8(length >> 8),
					UInt8(length & 0xFF),
				] + start))
		#expect(credential.count == 4 + length)
	}

	@Test(
		"Capabilities list what a session needs and one GREASE value each, and the extensions have one that the leaf lists"
	)
	func listsCapabilities() throws {
		/// Expects `values` to be `known` and one GREASE value, and returns that.
		func grease(
			in values: [UInt16], besides known: Set<UInt16>,
			sourceLocation: SourceLocation = #_sourceLocation
		) throws -> UInt16 {
			let grease = values.filter(Self.greaseValues.contains)
			#expect(grease.count == 1, sourceLocation: sourceLocation)
			#expect(values.count == known.count + 1, sourceLocation: sourceLocation)
			#expect(
				Set(values).subtracting(grease) == known,
				sourceLocation: sourceLocation)
			return try #require(grease.first, sourceLocation: sourceLocation)
		}

		var drawn: [[UInt16]] = []
		for _ in 0..<10 {
			let keyPackage = try MLS.Slim.KeyPackage(
				published: alice.makeKeyPackage().ownKeyPackage.keyPackage)
			let leaf = keyPackage.leafNode
			let capabilities = leaf.capabilities
			#expect(capabilities.versions == [.mls10])
			let extensionType = try grease(
				in: capabilities.extensions.map(\.rawValue),
				// `app_data_dictionary` and `slim_mls`.
				besides: [0x0006, 0x000C])
			drawn.append([
				extensionType,
				try grease(
					in: capabilities.cipherSuites.map(\.id), besides: [0x0021]),
				try grease(in: capabilities.proposals.map(\.rawValue), besides: []),
				try grease(
					in: capabilities.credentials.map(\.rawValue),
					besides: [0xF001]),
			])

			#expect(
				try grease(
					in: leaf.extensions.map(\.type.rawValue), besides: [0x0006])
					== extensionType)
			#expect(
				keyPackage.outerKeyPackage.extensions
					== [
						.init(
							type: .init(rawValue: extensionType),
							data: Data())
					])
		}
		for index in 0..<4 {
			#expect(Set(drawn.map { $0[index] }).count > 1, "always the same value")
		}
		#expect(drawn.contains { Set($0).count > 1 }, "one value for all fields")
	}

	@Test("Nothing is made for a key that isn't the descriptor's, or for suite 0")
	func refusesOtherKeys() throws {
		#expect(
			try KeyPackagePublication.makeLastResort(
				relay: "relay.example.com", descriptor: alice.descriptor,
				signingKey: bob.key) == nil)

		let classicalKey = try #require(
			IdentitySigningKey(
				suite: .suite0, scheme: .ed25519,
				seed: Data(repeating: 1, count: 32)))
		let classicalDescriptor = try #require(
			IdentityDescriptor(
				declaredKey: [0x03] + classicalKey.verifyingKey.rawRepresentation,
				by: alice.did))
		#expect(classicalDescriptor.key == classicalKey.verifyingKey)
		#expect(
			try KeyPackagePublication.makeLastResort(
				relay: "relay.example.com", descriptor: classicalDescriptor,
				signingKey: classicalKey) == nil)
	}

	@Test(
		"A KeyPackage read from the directory admits its owner to a group that requires the protocol's credential type, with only what the owner stored"
	)
	func foundsGroup() throws {
		let (alice, bob) = try foundGroup()
		#expect(bob.group.context == alice.group.context)
		#expect(bob.group.context.epoch == 1)
		#expect(bob.group.roster.count == 2)
		#expect(
			bob.group.context.extensions.contains {
				$0.type == .init(.requiredCapabilities)
			})

		// The seed, and a hash of the public key. Stored keys have to stay readable when the MLS
		// library changes.
		#expect(bob.own.initKey.count == 96)
		#expect(bob.own.encryptionKey.count == 96)

		// Each commit is signed with the sender's stored key and opened with the receiver's.
		#expect(
			try canCommit(alice, to: bob, sign: sign(with: alice.own.signatureKey)))
		#expect(try canCommit(bob, to: alice, sign: sign(with: bob.own.signatureKey)))
	}

	@Test(
		"A commit that changes the leaf key is valid only if the key before it signed the framing"
	)
	func framesWithPreviousKey() throws {
		let (alice, bob) = try foundGroup()
		let newKey = try MLDSA65.PrivateKey()
		// The credential stays, as in a member's first commit.
		let newIdentity = MLS.NewSigningIdentity(
			credential: alice.group.roster[0].presentation.credential,
			signatureKey: .init(newKey.publicKey.rawRepresentation))
		func canCommit(framingSignedBy framingKey: Data) throws -> Bool {
			try self.canCommit(
				alice, to: bob,
				sign: {
					let key =
						$0.role == .framedContent
						? framingKey : newKey.seedRepresentation
					return try sign(with: key)($0)
				}, newIdentity: newIdentity)
		}
		#expect(try canCommit(framingSignedBy: alice.own.signatureKey))
		// The library checks its own signature, so it's the sender that refuses this one.
		#expect {
			try canCommit(framingSignedBy: newKey.seedRepresentation)
		} throws: { error in
			if case MLS.CryptoError.signatureVerificationFailed = error {
				true
			} else {
				false
			}
		}
	}
}

/// The objects of both.
private func + (
	left: MLS.Slim.LargeObjectCarrier, right: MLS.Slim.LargeObjectCarrier
) -> MLS.Slim.LargeObjectCarrier {
	MLS.Slim.LargeObjectCarrier(
		hpkePublicKeys: left.hpkePublicKeys + right.hpkePublicKeys,
		signaturePublicKeys: left.signaturePublicKeys + right.signaturePublicKeys,
		credentials: left.credentials + right.credentials,
		hpkeCiphertexts: left.hpkeCiphertexts + right.hpkeCiphertexts,
		signatures: left.signatures + right.signatures)
}
