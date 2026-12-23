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

	@Test("A declared key gives the descriptor another implementation derives, or none")
	func derivesKnownDescriptors() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A change from a declared key to the first post-quantum key is continuous on its hop alone"
	)
	func firstPostQuantumKeyIsContinuous() throws {
		Issue.record("unimplemented")
	}
}
