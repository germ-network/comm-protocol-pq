import Foundation
import Testing

@testable import CommProtocol

struct SeatBindingTests {
	private let genesis: Identity
	private let second: Identity
	private let third: Identity

	init() throws {
		genesis = try Identity(seed: Data(repeating: 1, count: 32))
		second = try genesis.successor(seed: 2)
		third = try second.successor(seed: 3)
	}

	private func pin(_ identity: Identity, continuousFrom predecessors: Identity...) -> Pin {
		Pin(
			descriptor: identity.descriptor,
			continuousPredecessors: Set(predecessors.map(\.descriptor.reference)),
			keyRecord: nil, keyPackageRecord: nil, formatVersion: 1, revision: nil,
			supersededLineages: [], hasSeenPostQuantumKey: true)
	}

	@Test("A seat with the pinned descriptor is current")
	func pinnedDescriptorIsCurrent() throws {
		#expect(try genesis.seat().binding(under: pin(genesis)) == .current)
		#expect(
			try third.seat().binding(under: pin(third, continuousFrom: genesis, second))
				== .current)
	}

	@Test(
		"A seat with a predecessor is pending if the change from it was continuous, and broken if not"
	)
	func continuousPredecessorIsPending() throws {
		let (first, next) = (try genesis.seat(), try second.seat())
		let continuous = pin(third, continuousFrom: genesis, second)
		#expect(first.binding(under: continuous) == .pending)
		#expect(next.binding(under: continuous) == .pending)

		let partlyContinuous = pin(third, continuousFrom: second)
		#expect(first.binding(under: partlyContinuous) == .broken)
		#expect(next.binding(under: partlyContinuous) == .pending)
		#expect(next.binding(under: pin(third)) == .broken)
	}

	@Test(
		"A seat with a later descriptor of the lineage is ahead until the pin reaches it"
	)
	func laterDescriptorIsAhead() throws {
		let seat = try second.seat()
		#expect(seat.binding(under: pin(genesis)) == .ahead)
		#expect(seat.binding(under: pin(second, continuousFrom: genesis)) == .current)
		#expect(try third.seat().binding(under: pin(genesis)) == .ahead)
	}

	@Test(
		"A seat with another descriptor at the pinned depth, or of another lineage, is broken"
	)
	func otherDescriptorIsBroken() throws {
		let pin = pin(second, continuousFrom: genesis)
		#expect(try second.seat().binding(under: pin) == .current)
		#expect(try third.seat().binding(under: pin) == .ahead)

		let fork = try genesis.successor(seed: 4)
		let sameKey = try genesis.successor(seed: 2, authority: bobDID)
		let otherLineage = try second.successor(seed: 3, lineage: lineage(1))
		for other in [fork, sameKey, otherLineage] {
			#expect(try other.seat().binding(under: pin) == .broken)
		}
	}
}
