import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct LeafCredentialTests {
	/// Credentials made by another implementation, one for each context.
	struct Vector: Decodable {
		let name: String
		/// Makes the identity key.
		let seed: HexData
		/// The encoded descriptor of that key.
		let descriptor: HexData
		let contextTag: UInt16
		let contextValue: HexData
		let leafKeyScheme: UInt16
		let leafKey: HexData
		/// The hash that the identity key signs.
		let message: HexData
		let encoded: HexData

		var context: CredentialContext {
			get throws {
				switch contextTag {
				case 1: .oneToOne(groupID: contextValue.bytes)
				case 2: .bundle(id: contextValue.bytes)
				default: try #require(contextTag == 3 ? .prejoin : nil)
				}
			}
		}
	}

	private func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("leaf-credential", as: [Vector].self)
		#expect(vectors.map(\.contextTag) == [1, 2, 3])
		return vectors
	}

	private func signingKey(
		_ seed: Data, suite: ProtocolSuite = .suite1, scheme: SignatureScheme = .mldsa65
	) throws -> IdentitySigningKey {
		try #require(IdentitySigningKey(suite: suite, scheme: scheme, seed: seed))
	}

	private func descriptor(
		of key: IdentitySigningKey, authority: DID? = nil
	) throws -> IdentityDescriptor {
		try #require(
			IdentityDescriptor(
				key: key.verifyingKey, claim: .atproto(aliceDID), lineage: nil,
				depth: 0, authority: authority))
	}

	/// Bytes that are also text, so that nothing but its type can fail a text string in their
	/// place.
	private let reference = "\u{0}\u{1}" + String(repeating: "d", count: 32)
	private let signature = "signature"

	private var good: [Int: CBORItem] {
		[
			1: .bytes(Data(reference.utf8)), 2: [1, .bytes(Data("group".utf8))],
			3: 0x0905, 4: .bytes(Data(signature.utf8)),
		]
	}

	private func decodeCanonical(_ fields: [Int: CBORItem]) throws -> LeafCredential {
		try StrictCBOR.decodeCanonical(
			LeafCredential.self, from: CBORItem.sortedMap(fields).encoding)
	}

	/// Expects a good credential to be rejected after each of `changes`, for what the fields
	/// then say and not for how they are encoded.
	private func expectMalformed(after changes: [[Int: CBORItem]]) {
		#expect(throws: Never.self) { try decodeCanonical(good) }
		for change in changes {
			let changed = CBORItem.sortedMap(good.merging(change) { $1 }).encoding
			// `decodeCanonical` would also catch a value that decoding had altered.
			#expect(throws: DecodingError.self, "\(change)") {
				try StrictCBOR.decode(LeafCredential.self, from: changed)
			}
		}
	}

	@Test("What an identity key signs matches another implementation, in every context")
	func matchesKnownSignatureInputs() throws {
		for vector in try vectors() {
			let descriptor = try StrictCBOR.decodeCanonical(
				IdentityDescriptor.self, from: vector.descriptor.bytes)
			let inputs = LeafCredential.signatureInputs(
				descriptor: descriptor.reference, context: try vector.context,
				leafKeyScheme: vector.leafKeyScheme, leafKey: vector.leafKey.bytes)
			#expect(
				ProtocolSuite.suite1.hash(under: .leafCredential, over: inputs)
					== vector.message.bytes, "\(vector.name)")
		}
	}

	@Test("Credentials from another implementation decode, verify and encode back")
	func acceptsKnownCredentials() throws {
		for vector in try vectors() {
			let descriptor = try StrictCBOR.decodeCanonical(
				IdentityDescriptor.self, from: vector.descriptor.bytes)
			let credential = try StrictCBOR.decodeCanonical(
				LeafCredential.self, from: vector.encoded.bytes.asSlice)
			#expect(try signingKey(vector.seed.bytes).verifyingKey == descriptor.key)
			#expect(credential.descriptor == descriptor.reference)
			#expect(try credential.context == vector.context)
			#expect(credential.leafKeyScheme == vector.leafKeyScheme)
			#expect(credential.signature.startIndex == 0)
			#expect(
				credential.isSigned(by: descriptor, for: vector.leafKey.bytes),
				"\(vector.name)")
			#expect(try StrictCBOR.encode(credential) == vector.encoded.bytes)
		}
	}

	@Test("A credential verifies only for its own descriptor, context, leaf key and algorithm")
	func signatureIsBoundToWhatItCovers() throws {
		let key = try signingKey(Data(repeating: 1, count: 32))
		let otherKey = try signingKey(Data(repeating: 2, count: 32))
		let named = try descriptor(of: key)
		let sameKey = try descriptor(of: key, authority: bobDID)
		let other = try descriptor(of: otherKey)
		let leafKey = Data("leaf key".utf8)
		let id = Data("id".utf8)

		let contexts: [(CredentialContext, tag: Int, value: Data)] = [
			(.oneToOne(groupID: id), 1, id), (.bundle(id: id), 2, id),
			(.prejoin, 3, Data()),
			(.oneToOne(groupID: Data("id2".utf8)), 1, Data("id2".utf8)),
			(.bundle(id: Data("id2".utf8)), 2, Data("id2".utf8)),
			(.oneToOne(groupID: Data()), 1, Data()), (.bundle(id: Data()), 2, Data()),
		]
		for (context, tag, value) in contexts.prefix(3) {
			let credential = try #require(
				try LeafCredential(
					leafKey: leafKey, leafKeyScheme: 0x0905, context: context,
					descriptor: named, identityKey: key))
			#expect(credential.context == context)
			#expect(credential.isSigned(by: named, for: leafKey))
			#expect(!credential.isSigned(by: sameKey, for: leafKey))
			#expect(!credential.isSigned(by: other, for: leafKey))
			for leafKey in [
				Data("leaf kez".utf8), leafKey.dropLast(), leafKey + [0], Data(),
			] {
				#expect(!credential.isSigned(by: named, for: leafKey))
			}

			let fields: [Int: CBORItem] = [
				1: .bytes(named.reference.bytes),
				2: [.integer(tag), .bytes(value)],
				3: 0x0905, 4: .bytes(credential.signature),
			]
			#expect(try decodeCanonical(fields) == credential)
			func isSigned(
				after change: [Int: CBORItem], by descriptor: IdentityDescriptor
			) throws -> Bool {
				try decodeCanonical(fields.merging(change) { $1 })
					.isSigned(by: descriptor, for: leafKey)
			}

			for (otherContext, tag, value) in contexts where otherContext != context {
				#expect(
					try !isSigned(
						after: [2: [.integer(tag), .bytes(value)]],
						by: named))
			}
			#expect(try !isSigned(after: [3: 0x0904], by: named))
			#expect(
				try !isSigned(
					after: [1: .bytes(sameKey.reference.bytes)], by: sameKey))
			#expect(
				try !isSigned(
					after: [1: .bytes(sameKey.reference.bytes)], by: named))
			var flipped = credential.signature
			flipped[flipped.count / 2] ^= 1
			for signature in [flipped, credential.signature.dropLast(), Data()] {
				#expect(try !isSigned(after: [4: .bytes(signature)], by: named))
			}

			// Names one descriptor, but another's key signed it.
			let forged = try otherKey.signature(
				under: .leafCredential,
				over: LeafCredential.signatureInputs(
					descriptor: named.reference, context: context,
					leafKeyScheme: 0x0905, leafKey: leafKey))
			for descriptor in [named, other] {
				#expect(try !isSigned(after: [4: .bytes(forged)], by: descriptor))
			}
		}
	}

	@Test(
		"A credential is not signed by a key other than its descriptor's, nor by a suite-0 key"
	)
	func refusesToSignForAnotherDescriptor() throws {
		let key = try signingKey(Data(repeating: 1, count: 32))
		let otherKey = try signingKey(Data(repeating: 2, count: 32))
		let suite0Key = try signingKey(
			Data(repeating: 1, count: 32), suite: .suite0, scheme: .ed25519)
		func isMade(
			for descriptor: IdentityDescriptor, by key: IdentitySigningKey
		) throws -> Bool {
			try LeafCredential(
				leafKey: Data("leaf key".utf8), leafKeyScheme: 0x0905,
				context: .prejoin, descriptor: descriptor, identityKey: key) != nil
		}

		#expect(try isMade(for: descriptor(of: key), by: key))
		#expect(try !isMade(for: descriptor(of: key), by: otherKey))
		#expect(try !isMade(for: descriptor(of: suite0Key), by: suite0Key))
	}

	@Test("A prejoin context with a value, or an unknown context, is rejected")
	func rejectsUndefinedContexts() throws {
		let prejoin = good.merging([2: [3, .bytes(Data())]]) { $1 }
		#expect(try decodeCanonical(prejoin).context == .prejoin)

		let empty = CBORItem.bytes(Data())
		// -2 has the argument 1.
		expectMalformed(after: [
			[2: [3, .bytes(Data([0]))]],
			[2: [0, empty]], [2: [4, empty]], [2: [65537, empty]],
			[2: [-1, empty]], [2: [-2, empty]],
		])
	}

	@Test(
		"A credential that names a suite-0 descriptor, or something not a reference, is rejected"
	)
	func rejectsOtherReferences() throws {
		let suite0 = try #require(
			try IdentityDescriptorTests.vectors().first { $0.suite == 0 })
		let bytes = Data(reference.utf8)
		expectMalformed(after: [
			[1: .bytes(suite0.reference.bytes)],
			[1: .bytes(bytes.dropLast())], [1: .bytes(bytes + [0])],
			[1: .bytes(Data())],
			[1: .bytes(Data([0, 2]) + bytes.dropFirst(2))],
		])
	}

	@Test("Unknown keys, missing keys and any other encoding of a credential are rejected")
	func rejectsOtherEncodings() throws {
		let group = Data("group".utf8)
		expectMalformed(after: [
			[3: -1], [3: -0x0906], [3: 65536], [3: 0x1_0905],
			[2: .map([(1, .bytes(group))])], [2: [1, .bytes(group), 0]],
			[1: .text(reference)], [2: [1, .text("group")]], [4: .text(signature)],
		])
		for number in 1...4 {
			let missing = CBORItem.sortedMap(good.filter { $0.key != number }).encoding
			#expect(throws: DecodingError.self, "without key \(number)") {
				try StrictCBOR.decode(LeafCredential.self, from: missing)
			}
		}
		// Key 4 by its field's name, which sorts last too.
		let spelledOut =
			Data([0xa4])
			+ CBORItem.sortedMap(good.filter { $0.key != 4 }).encoding.dropFirst()
			+ CBORItem.text("signature").encoding
			+ CBORItem.bytes(Data(signature.utf8)).encoding
		#expect(throws: DecodingError.self) {
			try StrictCBOR.decode(LeafCredential.self, from: spelledOut)
		}

		let changes: [[Int: CBORItem]] = [
			[5: .null], [-1: .null],
			// 0x0905 in four bytes.
			[3: .encoded(Data([0x1a, 0, 0, 0x09, 0x05]))],
		]
		var encodings = changes.map {
			CBORItem.sortedMap(good.merging($0) { $1 }).encoding
		}
		encodings.append(
			CBORItem.map(good.sorted { $0.key > $1.key }.map { ($0, $1) }).encoding)
		encodings.append(CBORItem.sortedMap(good).encoding + [0])
		for (index, encoding) in encodings.enumerated() {
			#expect(throws: (any Error).self, "encoding \(index)") {
				try StrictCBOR.decodeCanonical(LeafCredential.self, from: encoding)
			}
		}
	}

	@Test("Suite 1 has a CredentialType and suite 0 has none")
	func onlyPostQuantumSuitesHaveCredentialTypes() throws {
		#expect(ProtocolSuite.suite0.credentialType == nil)
		#expect(ProtocolSuite.suite1.credentialType == 0xF001)
	}
}
