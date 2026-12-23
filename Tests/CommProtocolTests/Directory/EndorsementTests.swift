import Foundation
import Testing

@testable import CommProtocol

struct EndorsementTests {
	private let carolDID = DID("did:plc:carol")!

	/// Returns a genesis of Alice's and its successors, with these authorities, and the hops
	/// from each to the next.
	private func chain(_ authorities: DID?...) throws -> ([Identity], hops: [SuccessionHop]) {
		var chain = [
			try Identity(seed: Data(repeating: 1, count: 32), authority: authorities[0])
		]
		for (index, authority) in authorities.enumerated().dropFirst() {
			chain.append(
				try chain[index - 1].successor(
					seed: UInt8(index + 1), authority: authority))
		}
		return (chain, try zip(chain, chain.dropFirst()).map { try $0.hop(to: $1) })
	}

	private func endorsement(
		of hops: [SuccessionHop], for did: DID = aliceDID, by authority: DID = bobDID,
		at path: RecordPath = .authority(for: aliceDID)
	) throws -> VerifiedRecord<AuthorityRecord> {
		VerifiedRecord(
			AuthorityRecord(did: did, proofs: try hops.map { try $0.proof.proofHash }),
			in: authority, at: path, cid: "authority record", revision: "3l22222222222")
	}

	/// Reads Alice's change from the first identity of `chain` to the last.
	private func readChange(
		over chain: ([Identity], hops: [SuccessionHop]),
		endorsedBy authorityRecords: [VerifiedRecord<AuthorityRecord>]
	) throws -> KeyRecordReading? {
		let (identities, hops) = chain
		let pin = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try identities[0].keyRecord(at: 2)],
				comparedWith: nil)?.acceptedPin)
		let record = try #require(identities.last).keyRecord(
			through: hops, counter: 2, at: 3)
		return KeyRecordReading(
			of: aliceDID, from: [record], comparedWith: pin,
			endorsedBy: authorityRecords)
	}

	private func unendorsedHops(_ reading: KeyRecordReading?) -> [SuccessionHop]? {
		if case .unendorsed(let hops, _, _) = reading { hops } else { nil }
	}

	@Test(
		"A succession is endorsed by its proof hash in the record that its predecessor's authority keeps for the DID"
	)
	func acceptsEndorsement() throws {
		let change = try chain(bobDID, nil)
		let (identities, hops) = change
		#expect(try unendorsedHops(readChange(over: change, endorsedBy: [])) == hops)

		let other = try identities[0].hop(to: identities[0].successor(seed: 9))
		let record = try endorsement(of: [other] + hops)
		let pin = try readChange(over: change, endorsedBy: [record])?.acceptedPin
		#expect(pin?.descriptor == identities[1].descriptor)
		#expect(pin?.continuousPredecessors == [identities[0].descriptor.reference])
	}

	@Test(
		"A record in another repository, at another path, for another DID or without the proof hash endorses nothing"
	)
	func ignoresOtherRecords() throws {
		let change = try chain(bobDID, nil)
		let (identities, hops) = change
		let other = try identities[0].hop(to: identities[0].successor(seed: 9))
		let ignored = [
			"the user's repository": try endorsement(of: hops, by: aliceDID),
			"another repository": try endorsement(of: hops, by: carolDID),
			"record key": try endorsement(of: hops, at: .authority(for: carolDID)),
			"another kind of record": try endorsement(
				of: hops, at: .currentKey(.suite1)),
			"DID": try endorsement(of: hops, for: carolDID),
			"other proof hash": try endorsement(of: [other]),
			"no proof hash": try endorsement(of: []),
		]
		for (fault, record) in ignored {
			let reading = try readChange(over: change, endorsedBy: [record])
			#expect(unendorsedHops(reading) == hops, "\(fault)")
		}
		let control = try readChange(over: change, endorsedBy: [endorsement(of: hops)])
		#expect(control?.acceptedPin != nil)
	}

	@Test(
		"A change of authority is endorsed by the old authority, not by the new one"
	)
	func asksTheOldAuthority() throws {
		let change = try chain(bobDID, carolDID)
		let byNew = try endorsement(of: change.hops, by: carolDID)
		#expect(
			try unendorsedHops(readChange(over: change, endorsedBy: [byNew]))
				== change.hops)
		let byOld = try endorsement(of: change.hops, by: bobDID)
		#expect(try readChange(over: change, endorsedBy: [byOld])?.acceptedPin != nil)
	}

	@Test(
		"One record endorses every succession from its authority, and none from another"
	)
	func countsPerAuthority() throws {
		let change = try chain(bobDID, bobDID, carolDID, nil)
		let hops = change.hops
		let byBob = try endorsement(of: hops, by: bobDID)
		let byCarol = try endorsement(of: hops, by: carolDID)
		#expect(
			try unendorsedHops(readChange(over: change, endorsedBy: [byBob]))
				== [hops[2]])
		#expect(
			try unendorsedHops(readChange(over: change, endorsedBy: [byCarol]))
				== [hops[0], hops[1]])
		#expect(
			try readChange(over: change, endorsedBy: [byBob, byCarol])?.acceptedPin
				!= nil)
	}

	@Test(
		"One record that lists the proof hash is enough, whatever the authority's other records say"
	)
	func acceptsAnyEndorsingRecord() throws {
		let change = try chain(bobDID, nil)
		let endorsing = try endorsement(of: change.hops)
		let silent = try endorsement(of: [])
		for records in [[endorsing, silent], [silent, endorsing]] {
			#expect(
				try readChange(over: change, endorsedBy: records)?.acceptedPin
					!= nil)
		}
	}

	@Test(
		"A held change is released by an endorsement that comes later"
	)
	func releasesHeldChange() throws {
		let change = try chain(bobDID, nil)
		let (identities, hops) = change
		let held = try readChange(over: change, endorsedBy: [])
		guard case .unendorsed(_, let holding, _) = held else {
			Issue.record("Not held")
			return
		}
		#expect(holding.descriptor == identities[0].descriptor)

		let record = try identities[1].keyRecord(through: hops, counter: 2, at: 3)
		let released = KeyRecordReading(
			of: aliceDID, from: [record], comparedWith: holding,
			endorsedBy: [try endorsement(of: hops)])
		#expect(released?.acceptedPin?.descriptor == identities[1].descriptor)
		#expect(
			released?.acceptedPin?.continuousPredecessors
				== [identities[0].descriptor.reference])
	}
}
