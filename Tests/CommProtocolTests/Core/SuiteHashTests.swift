import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct SuiteHashTests {
	struct Vector: Decodable {
		let name: String
		let suite: UInt16
		let label: String
		let inputs: [HexData]
		let digest: HexData
	}

	@Test("Every label's hash matches an independently computed digest")
	func matchesKnownAnswers() throws {
		let vectors = try VectorFile.load("sequence-hash", as: [Vector].self)
		#expect(Set(vectors.map(\.label)) == Set(Label.allCases.map(\.rawValue)))
		for vector in vectors {
			let suite = try #require(ProtocolSuite(rawValue: vector.suite))
			let label = try #require(Label(rawValue: vector.label))
			let digest = suite.hash(
				under: label, over: vector.inputs.map { .bytes($0.bytes) })
			#expect(digest == vector.digest.bytes, "\(vector.name)")
		}
	}

	@Test("Each kind of value enters in its own byte form, and a list as its labelled hash")
	func inputsTakeTheirByteForms() throws {
		let vectors = try VectorFile.load("sequence-hash", as: [Vector].self)
		func digest(_ name: String) throws -> Data {
			try #require(vectors.first { $0.name == name }).digest.bytes
		}
		let descriptor = HashInput.bytes(Data([0, 1]) + Data(repeating: 0xa1, count: 32))
		func keyRecord(proofs: [HashInput], counter: UInt64) -> Data {
			ProtocolSuite.suite1.hash(
				under: .keyRecord,
				over: [
					.list(.versions, [.uint16(1)]),
					descriptor,
					.list(.successionChain, proofs),
					.utf8("did:plc:ewvi7nxzyoun6zhxrhs64oiz"),
					.uint64(counter),
					.utf8("lexicon.placeholder.messaging.currentKey"),
					.utf8("1"),
				])
		}

		#expect(
			try keyRecord(
				proofs: [.utf8("proof one"), .utf8("proof two")], counter: 258)
				== digest("key record"))
		#expect(try keyRecord(proofs: [], counter: 1) == digest("key record, genesis"))
		#expect(
			try ProtocolSuite.suite1.hash(
				under: .leafCredential,
				over: [
					descriptor, .uint16(3), .absent, .uint16(0x0905),
					.bytes(Data(repeating: 0x43, count: 1952)),
				]) == digest("leaf credential, prejoin"))
	}
}
