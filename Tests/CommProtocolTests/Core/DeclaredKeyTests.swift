import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct DeclaredKeyTests {
	/// Derivations made by another implementation.
	struct Vector: Decodable {
		let name: String
		let did: String
		/// The declaration's `currentKey`.
		let currentKey: HexData
		/// The encoded suite-0 descriptor, or `nil` if there is none.
		let descriptor: HexData?
		let reference: HexData?
	}

	private func vectors() throws -> [Vector] {
		let vectors = try VectorFile.load("declaration-key", as: [Vector].self)
		#expect(vectors.count { $0.descriptor != nil } == 3)
		#expect(vectors.count { $0.descriptor == nil } == 7)
		return vectors
	}

	private func derive(_ vector: Vector) throws -> IdentityDescriptor? {
		IdentityDescriptor(
			declaredKey: vector.currentKey.bytes.asSlice,
			by: try #require(DID(vector.did)))
	}

	@Test("A declared key gives the descriptor another implementation derives, or none")
	func derivesKnownDescriptors() throws {
		for vector in try vectors() {
			let descriptor = try derive(vector)
			#expect(
				try descriptor.map { try StrictCBOR.encode($0) }
					== vector.descriptor?.bytes, "\(vector.name)")
			#expect(
				descriptor?.reference.bytes == vector.reference?.bytes,
				"\(vector.name)")
		}
	}

	@Test(
		"A change from a declared key to the first post-quantum key is continuous on its hop alone"
	)
	func firstPostQuantumKeyIsContinuous() throws {
		let declared = try #require(
			try vectors().first { $0.name == "an Ed25519 key" })
		let classical = try #require(try derive(declared))
		let succession = try #require(
			try VectorFile.load("succession", as: [SuccessionProofTests.Vector].self)
				.first { $0.name == "from a suite-0 descriptor" })
		let hop = SuccessionHop(
			predecessor: classical,
			proof: try StrictCBOR.decodeCanonical(
				SuccessionProof.self, from: succession.encoded.bytes))

		let continuity = Continuity.classify(
			from: classical, to: try succession.to, through: [hop]
		) { _ in
			Issue.record("the hop needs no endorsement")
			return false
		}
		#expect(continuity == .continuous)
	}
}
