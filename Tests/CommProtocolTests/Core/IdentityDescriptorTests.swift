import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct IdentityDescriptorTests {
	/// Encodings and references computed by another implementation.
	struct Vector: Decodable {
		let name: String
		let suite: UInt16
		let scheme: UInt16
		let publicKey: HexData
		let did: String
		let lineage: HexData?
		let depth: UInt64
		let authority: String?
		let encoded: HexData
		let reference: HexData

		func descriptor() throws -> IdentityDescriptor {
			let suite = try #require(ProtocolSuite(rawValue: suite))
			let scheme = try #require(SignatureScheme(rawValue: scheme))
			let key = try #require(
				IdentityVerifyingKey(
					suite: suite, scheme: scheme,
					rawRepresentation: publicKey.bytes))
			let did = try #require(DID(did))
			let lineage = try lineageID()
			let authority = try authority.map { try #require(DID($0)) }
			return try #require(
				IdentityDescriptor(
					key: key, claim: .atproto(did), lineage: lineage,
					depth: depth, authority: authority))
		}

		func lineageID() throws -> LineageID? {
			try lineage.map {
				LineageID(genesis: try #require(IdentityDescriptorRef($0.bytes)))
			}
		}

		/// The encoded map's values by key.
		var fields: [Int: CBORItem] {
			[
				1: .integer(Int(suite)),
				2: [.integer(Int(scheme)), .bytes(publicKey.bytes)],
				3: [1, .bytes(Data(did.utf8))],
				4: lineage.map { .bytes($0.bytes) } ?? .null,
				5: .integer(Int(depth)),
				6: authority.map { .text($0) } ?? .null,
			]
		}
	}

	static func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("identity-descriptor", as: [Vector].self)
		#expect(vectors.map(\.suite) == [1, 1, 1, 1, 0, 1])
		#expect(vectors.map(\.depth) == [0, 0, 1, 258, 0, 1])
		#expect(
			vectors.map { $0.authority != nil } == [
				false, true, false, true, false, false,
			])
		return vectors
	}

	/// Bytes that are also text, so that nothing but its type can fail a text string in their
	/// place.
	private let publicKey = String(repeating: "k", count: 1952)
	private let subject = "did:plc:alice"
	private let lineage = "\u{0}\u{1}" + String(repeating: "d", count: 32)

	private var genesis: [Int: CBORItem] {
		[
			1: 1, 2: [0x0905, .bytes(Data(publicKey.utf8))],
			3: [1, .bytes(Data(subject.utf8))], 4: .null, 5: 0, 6: .null,
		]
	}

	private var successor: [Int: CBORItem] {
		genesis.merging([
			4: .bytes(Data(lineage.utf8)), 5: 1, 6: .text("did:web:authority"),
		]) { $1 }
	}

	private func decodeCanonical(_ encoded: Data) throws -> IdentityDescriptor {
		try StrictCBOR.decodeCanonical(IdentityDescriptor.self, from: encoded)
	}

	/// Expects `fields` to decode, and to be rejected after each of `changes`, for what the
	/// fields then say and not for how they are encoded.
	private func expectMalformed(
		_ fields: [Int: CBORItem], after changes: [[Int: CBORItem]]
	) {
		#expect(throws: Never.self) {
			try decodeCanonical(CBORItem.sortedMap(fields).encoding)
		}
		for change in changes {
			let changed = CBORItem.sortedMap(fields.merging(change) { $1 }).encoding
			// `decodeCanonical` would also catch a value that decoding had altered.
			#expect(throws: DecodingError.self, "\(change)") {
				try StrictCBOR.decode(IdentityDescriptor.self, from: changed)
			}
		}
	}

	@Test("Descriptors encode, and are referred to, as in another implementation")
	func matchesKnownEncodingsAndReferences() throws {
		for vector in try Self.vectors() {
			let descriptor = try vector.descriptor()
			#expect(
				try StrictCBOR.encode(descriptor) == vector.encoded.bytes,
				"\(vector.name)")
			#expect(
				descriptor.reference.bytes == vector.reference.bytes,
				"\(vector.name)")
		}
	}

	@Test("Known encodings decode to the fields they were made from")
	func decodesKnownEncodings() throws {
		for vector in try Self.vectors() {
			let descriptor = try decodeCanonical(vector.encoded.bytes.asSlice)
			#expect(descriptor.key.suite.rawValue == vector.suite)
			#expect(descriptor.key.scheme.rawValue == vector.scheme)
			#expect(descriptor.key.rawRepresentation == vector.publicKey.bytes)
			#expect(try descriptor.claim == .atproto(#require(DID(vector.did))))
			#expect(try descriptor.lineage == vector.lineageID())
			#expect(descriptor.depth == vector.depth)
			#expect(descriptor.authority?.description == vector.authority)
			#expect(try descriptor == vector.descriptor())
			#expect(try StrictCBOR.encode(descriptor) == vector.encoded.bytes)
		}
	}

	@Test("A descriptor that breaks one condition of being well formed is rejected")
	func rejectsMalformedDescriptors() throws {
		let key = Data(publicKey.utf8)
		let did = CBORItem.bytes(Data(subject.utf8))
		// The negative integers have the arguments of the values they replace.
		expectMalformed(
			genesis,
			after: [
				[1: 2], [1: 65537], [1: -2],
				[2: [0x0807, .bytes(key.prefix(32))]],
				[2: [0x0904, .bytes(key)]],
				[2: [0x1_0905, .bytes(key)]], [2: [-0x0906, .bytes(key)]],
				[2: [0x0905, .bytes(key.dropLast())]],
				[2: [0x0905, .bytes(key + [0])]],
				[3: [0, did]], [3: [2, did]], [3: [65537, did]], [3: [-2, did]],
				[3: [1, .bytes(Data())]], [3: [1, .bytes(Data([0x64, 0xff]))]],
				[2: .map([(0x0905, .bytes(key))])], [3: .map([(1, did)])],
				[2: [0x0905, .bytes(key), 0]], [3: [1, did, 0]],
				[5: 1], [5: -1],
				// 0 as a tagged big number, then as a float.
				[5: .encoded(Data([0xc2, 0x41, 0]))],
				[5: .encoded(Data([0xf9, 0, 0]))],
				[4: .bytes(Data(lineage.utf8))],
				[6: .text("")],
			])

		let reference = Data(lineage.utf8)
		expectMalformed(
			successor,
			after: [
				[5: 0], [5: -2],
				[4: .null],
				[4: .bytes(Data())], [4: .bytes(reference.dropLast())],
				[4: .bytes(reference + [0])],
				[4: .bytes(Data([0, 2]) + reference.dropFirst(2))],
				[6: .text("")],
			])
	}

	@Test("A suite-0 descriptor is rejected unless it is a genesis without an authority")
	func rejectsOtherSuite0Forms() throws {
		let vector = try #require(try Self.vectors().first { $0.suite == 0 })
		expectMalformed(
			vector.fields,
			after: [
				[4: .bytes(vector.reference.bytes), 5: 1],
				[6: .text("did:web:authority")],
				[2: [0x0905, .bytes(Data(publicKey.utf8))]],
			])
	}

	@Test("Unknown keys, missing keys and any other encoding of a descriptor are rejected")
	func rejectsOtherEncodings() throws {
		let changes: [(of: [Int: CBORItem], [Int: CBORItem])] = [
			(genesis, [7: .null]), (genesis, [-1: .null]),
			(genesis, [4: .undefined]), (genesis, [6: .undefined]),
			(genesis, [2: [0x0905, .text(publicKey)]]),
			(genesis, [3: [1, .text(subject)]]),
			(successor, [4: .text(lineage)]),
			(successor, [6: .bytes(Data("did:web:authority".utf8))]),
			// 1 and 0 in two bytes.
			(genesis, [1: .encoded(Data([0x18, 1]))]),
			(genesis, [5: .encoded(Data([0x18, 0]))]),
		]
		var encodings = changes.map { fields, change in
			CBORItem.sortedMap(fields.merging(change) { $1 }).encoding
		}
		for number in [4, 6] {
			encodings.append(
				CBORItem.sortedMap(genesis.filter { $0.key != number }).encoding)
		}
		encodings.append(
			CBORItem.map(genesis.sorted { $0.key > $1.key }.map { ($0, $1) }).encoding)
		let good = CBORItem.sortedMap(genesis).encoding
		encodings.append(good + [0])

		// `decode` reads a missing lineage or authority as null.
		for number in [1, 2, 3, 5] {
			let missing = CBORItem.sortedMap(genesis.filter { $0.key != number })
			#expect(throws: DecodingError.self, "without key \(number)") {
				try StrictCBOR.decode(
					IdentityDescriptor.self, from: missing.encoding)
			}
		}
		// Key 6 by its field's name, which sorts last too.
		let spelledOut =
			Data([0xa6])
			+ CBORItem.sortedMap(genesis.filter { $0.key != 6 }).encoding.dropFirst()
			+ CBORItem.text("authority").encoding + CBORItem.null.encoding
		#expect(throws: DecodingError.self) {
			try StrictCBOR.decode(IdentityDescriptor.self, from: spelledOut)
		}

		#expect(throws: Never.self) { try decodeCanonical(good) }
		#expect(throws: Never.self) {
			try decodeCanonical(CBORItem.sortedMap(successor).encoding)
		}
		for (index, encoding) in encodings.enumerated() {
			#expect(throws: (any Error).self, "encoding \(index)") {
				try decodeCanonical(encoding)
			}
		}
	}

	@Test("A descriptor that would not be well formed cannot be made")
	func refusesToMakeMalformedDescriptors() throws {
		let vectors = try Self.vectors()
		let suite1Key = try vectors[0].descriptor().key
		let suite0Key = try #require(vectors.first { $0.suite == 0 }).descriptor().key
		let lineage = try #require(try vectors[2].lineageID())
		let authority = try #require(DID("did:web:authority"))
		func isMade(
			_ key: IdentityVerifyingKey, _ lineage: LineageID?, _ depth: UInt64,
			_ authority: DID? = nil
		) -> Bool {
			IdentityDescriptor(
				key: key, claim: .atproto(aliceDID), lineage: lineage, depth: depth,
				authority: authority) != nil
		}

		#expect(isMade(suite1Key, nil, 0, authority))
		#expect(isMade(suite1Key, lineage, 1, authority))
		#expect(isMade(suite1Key, lineage, .max))
		#expect(!isMade(suite1Key, nil, 1))
		#expect(!isMade(suite1Key, lineage, 0))

		#expect(isMade(suite0Key, nil, 0))
		#expect(!isMade(suite0Key, nil, 1))
		#expect(!isMade(suite0Key, lineage, 0))
		#expect(!isMade(suite0Key, lineage, 1))
		#expect(!isMade(suite0Key, nil, 0, authority))
	}

	@Test("A genesis starts its lineage, and its successors stay in it")
	func lineageStartsAtTheGenesis() throws {
		let descriptors = try Self.vectors().map { try $0.descriptor() }
		for (genesis, successors) in [(0, [2, 3]), (1, []), (4, [5])] {
			let genesis = descriptors[genesis]
			#expect(genesis.lineageID.genesis == genesis.reference)
			for successor in successors {
				#expect(descriptors[successor].lineageID == genesis.lineageID)
			}

			let encoded = try StrictCBOR.encode(genesis.lineageID)
			#expect(encoded == CBORItem.bytes(genesis.reference.bytes).encoding)
			#expect(
				try StrictCBOR.decodeCanonical(LineageID.self, from: encoded)
					== genesis.lineageID)
		}
	}

	@Test("A descriptor stored as JSON reads back, and one made malformed there is rejected")
	func survivesJSON() throws {
		for vector in try Self.vectors() {
			let descriptor = try vector.descriptor()
			let stored = try JSONEncoder().encode(descriptor)
			#expect(
				try JSONDecoder().decode(IdentityDescriptor.self, from: stored)
					== descriptor)
		}

		let stored = String(
			decoding: try JSONEncoder().encode(Self.vectors()[0].descriptor()),
			as: UTF8.self)
		let edited = stored.replacing("\"depth\":0", with: "\"depth\":1")
		#expect(edited != stored)
		#expect(throws: DecodingError.self) {
			try JSONDecoder().decode(IdentityDescriptor.self, from: Data(edited.utf8))
		}
	}
}
