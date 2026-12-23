import Foundation
import Testing

@testable import CommProtocol

struct ContinuityTests {
	/// Returns a genesis and its successors, with these authorities.
	private func chain(_ authorities: DID?...) throws -> [Identity] {
		var chain = [
			try Identity(seed: Data(repeating: 1, count: 32), authority: authorities[0])
		]
		for (index, authority) in authorities.enumerated().dropFirst() {
			chain.append(
				try chain[index - 1].successor(
					seed: UInt8(index + 1), authority: authority))
		}
		return chain
	}

	private func hop(from predecessor: Identity, to successor: Identity) throws -> SuccessionHop
	{
		SuccessionHop(
			predecessor: predecessor.descriptor,
			proof: try predecessor.proof(to: successor))
	}

	/// Returns the hops from each identity to the next.
	private func hops(_ chain: [Identity]) throws -> [SuccessionHop] {
		try zip(chain, chain.dropFirst()).map { try hop(from: $0, to: $1) }
	}

	/// Returns the hop with its signatures exchanged, so that neither is good.
	private func invalid(_ hop: SuccessionHop) -> SuccessionHop {
		SuccessionHop(
			predecessor: hop.predecessor,
			proof: SuccessionProof(
				from: hop.proof.from, to: hop.proof.to,
				fromSignature: hop.proof.toSignature,
				toSignature: hop.proof.fromSignature))
	}

	private func classify(
		from pinned: Identity, to current: Identity, through hops: [SuccessionHop],
		isEndorsed: (SuccessionHop) -> Bool = { _ in true }
	) -> Continuity {
		Continuity.classify(
			from: pinned.descriptor, to: current.descriptor, through: hops,
			isEndorsed: isEndorsed)
	}

	@Test(
		"Valid, endorsed hops from the known key to the current one make the change continuous"
	)
	func followsValidEndorsedHops() throws {
		for chain in [
			try chain(nil, nil), try chain(nil, nil, nil, nil),
			try chain(bobDID, bobDID, bobDID, bobDID),
		] {
			let hops = try hops(chain)
			for pinned in chain.dropLast() {
				#expect(
					classify(from: pinned, to: chain.last!, through: hops)
						== .continuous)
			}
		}
	}

	@Test("Hops before the known key affect nothing, valid or not")
	func ignoresHopsBeforeThePin() throws {
		let chain = try chain(bobDID, nil, nil)
		let hops = try hops(chain)
		let abandoned = try chain[1].successor(seed: 9)
		for earlier in [
			[invalid(hops[0])], [hops[0]],
			[hops[0], try hop(from: chain[1], to: abandoned)],
		] {
			#expect(
				classify(
					from: chain[1], to: chain[2], through: earlier + [hops[1]],
					isEndorsed: { _ in false }) == .continuous)
		}
	}

	@Test("Only a hop from a descriptor that names an authority needs an endorsement")
	func asksOnlyForNamedAuthorities() throws {
		func asked(_ chain: [Identity], pin: Int) throws -> [SuccessionHop] {
			var asked: [SuccessionHop] = []
			let result = classify(
				from: chain[pin], to: chain.last!, through: try hops(chain)
			) {
				asked.append($0)
				return true
			}
			#expect(result == .continuous)
			return asked
		}
		func predecessors(_ hops: [SuccessionHop]) -> [IdentityDescriptor] {
			hops.map(\.predecessor)
		}

		let unnamed = try chain(nil, nil, bobDID)
		#expect(try asked(unnamed, pin: 0).isEmpty)
		#expect(
			classify(
				from: unnamed[0], to: unnamed[2], through: try hops(unnamed),
				isEndorsed: { _ in false }) == .continuous)

		let mixed = try chain(bobDID, nil, bobDID, bobDID)
		#expect(
			try predecessors(asked(mixed, pin: 0))
				== [mixed[0].descriptor, mixed[2].descriptor])
		#expect(try predecessors(asked(mixed, pin: 1)) == [mixed[2].descriptor])
	}

	@Test("Hops without their endorsement are reported, oldest first")
	func reportsUnendorsedHops() throws {
		let chain = try chain(bobDID, bobDID, bobDID, nil)
		let hops = try hops(chain)
		#expect(
			classify(from: chain[0], to: chain[3], through: hops) { $0 == hops[1] }
				== .unendorsed([hops[0], hops[2]]))
		#expect(classify(from: chain[0], to: chain[3], through: hops) == .continuous)
	}

	@Test(
		"A hop missing at the start, in the middle or at the end makes the change discontinuous"
	)
	func missingHopIsDiscontinuous() throws {
		let chain = try chain(nil, nil, nil, nil)
		let hops = try hops(chain)
		#expect(classify(from: chain[0], to: chain[3], through: hops) == .continuous)
		for hops in [
			[], Array(hops.dropFirst()), [hops[0], hops[2]], Array(hops.dropLast()),
		] {
			#expect(
				classify(from: chain[0], to: chain[3], through: hops)
					== .discontinuous)
		}
	}

	@Test("An invalid hop makes the change discontinuous, endorsed or not")
	func invalidHopIsDiscontinuous() throws {
		let chain = try chain(bobDID, bobDID, bobDID, bobDID, nil)
		let good = try hops(chain)
		for index in 1..<good.count {
			var hops = good
			hops[index] = invalid(hops[index])
			for isEndorsed in [true, false] {
				#expect(
					classify(
						from: chain[1], to: chain[4], through: hops,
						isEndorsed: { _ in isEndorsed }) == .discontinuous,
					"hop \(index)")
			}
		}
	}

	@Test("A change to another lineage, or to another branch of a fork, is discontinuous")
	func otherLineagesAndForksAreDiscontinuous() throws {
		let chain = try chain(nil, nil)
		let known = try hops(chain)
		let otherGenesis = try Identity(seed: Data(repeating: 9, count: 32))
		let unproven = try chain[1].successor(seed: 9)
		for current in [otherGenesis, unproven] {
			for hops in [[], known, known + [try hop(from: chain[1], to: chain[0])]] {
				#expect(
					classify(from: chain[1], to: current, through: hops)
						== .discontinuous)
			}
		}
		#expect(
			classify(
				from: chain[1], to: otherGenesis,
				through: [try hop(from: chain[1], to: otherGenesis)])
				== .discontinuous)

		let fork = try chain[0].successor(seed: 9)
		let forked = try hop(from: chain[0], to: fork)
		#expect(classify(from: chain[0], to: chain[1], through: known) == .continuous)
		#expect(classify(from: chain[0], to: fork, through: [forked]) == .continuous)
		for hops in [[forked], known + [forked], [try hop(from: chain[1], to: fork)]] {
			#expect(
				classify(from: chain[1], to: fork, through: hops) == .discontinuous)
		}
	}

	@Test("Staying at a key, or going back to an earlier one, is not a continuous change")
	func changeIsForwardOnly() throws {
		let chain = try chain(nil, nil, nil)
		let hops = try hops(chain)
		for (pinned, current) in [(0, 0), (1, 1), (2, 2), (1, 0), (2, 1), (2, 0)] {
			#expect(
				classify(from: chain[pinned], to: chain[current], through: hops)
					== .discontinuous, "\(pinned) to \(current)")
		}
	}
}
