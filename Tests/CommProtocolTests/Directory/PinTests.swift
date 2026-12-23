import Foundation
import Testing

@testable import CommProtocol

struct PinTests {
	private let classical: Identity
	private let postQuantum: Pin

	init() throws {
		classical = try Identity(seed: Data(repeating: 1, count: 32), suite: .suite0)
		let current = try classical.successor(seed: 2, authority: bobDID)
		postQuantum = Pin(
			descriptor: current.descriptor,
			continuousPredecessors: [classical.descriptor.reference],
			keyRecord: .init(counter: (1 << 53) - 1, cid: "key"),
			keyPackageRecord: .init(counter: 2, cid: "package"), formatVersion: 3,
			revision: "3l22222222222", supersededLineages: [lineage(2), lineage(1)],
			hasSeenPostQuantumKey: true)
	}

	@Test("A stored pin decodes to the same pin, in JSON and in CBOR")
	func survivesStorage() throws {
		let classicalPin = try #require(
			Pin(classical: classical.descriptor, replacing: nil))
		for pin in [postQuantum, classicalPin] {
			let json = try JSONEncoder().encode(pin)
			#expect(try JSONDecoder().decode(Pin.self, from: json) == pin)
			let cbor = try StrictCBOR.encode(pin)
			#expect(try StrictCBOR.decode(Pin.self, from: cbor) == pin)
		}
	}

	@Test(
		"A classical pin holds a classical key and nothing else, and never replaces one that has seen a post-quantum key"
	)
	func pinsClassicalKeys() throws {
		func classicalPin(_ identity: Identity) -> Pin {
			Pin(
				descriptor: identity.descriptor, continuousPredecessors: [],
				keyRecord: nil, keyPackageRecord: nil, formatVersion: 0,
				revision: nil, supersededLineages: [], hasSeenPostQuantumKey: false)
		}
		let other = try Identity(seed: Data(repeating: 9, count: 32), suite: .suite0)
		let pin = Pin(classical: classical.descriptor, replacing: nil)
		#expect(pin == classicalPin(classical))
		#expect(
			Pin(classical: other.descriptor, replacing: pin) == classicalPin(other))

		#expect(Pin(classical: postQuantum.descriptor, replacing: nil) == nil)
		#expect(Pin(classical: classical.descriptor, replacing: postQuantum) == nil)
	}
}
