import Foundation
import Testing

@testable import CommProtocol

struct ReplacedKeyPackageTests {
	private let alice: Identity
	/// Alice's key at first contact.
	private let reading: KeyRecordReading

	init() throws {
		alice = try Identity(seed: Data(repeating: 1, count: 32))
		reading = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try alice.keyRecord(at: 3)], comparedWith: nil)
		)
	}

	/// Reads the KeyPackage named `name`.
	private func read(
		_ name: String, from records: [ReplacedKeyPackageRecord],
		under keyReading: KeyRecordReading?, by mls: SampleKeyPackages
	) -> ReplacedKeyPackageReading {
		ReplacedKeyPackageReading(
			of: SlimKeyPackageRef(Data(name.utf8)), from: records, under: keyReading,
			validatedBy: mls)
	}

	private func replaced(
		_ record: VerifiedRecord<KeyPackageRecord>
	) throws -> ReplacedKeyPackageRecord {
		try #require(ReplacedKeyPackageRecord(record))
	}

	/// Reads the later key record of `identity` against the pin of `reading`.
	private func readChange(
		to identity: Identity, through hops: [SuccessionHop] = [], at revision: Int = 4,
		from reading: KeyRecordReading
	) throws -> KeyRecordReading {
		let pin: Pin = try #require(reading.acceptedPin)
		let record = try identity.keyRecord(through: hops, counter: 2, at: revision)
		return try #require(
			KeyRecordReading(of: aliceDID, from: [record], comparedWith: pin))
	}

	private func usable(
		_ record: ReplacedKeyPackageRecord, of identity: Identity
	) -> ReplacedKeyPackageReading {
		.usable(ReplacedKeyPackage(descriptor: identity.descriptor, record: record))
	}

	@Test(
		"The current record is usable if it holds the KeyPackage"
	)
	func acceptsCurrentRecord() throws {
		let named = try alice.keyPackage("named")
		let another = try alice.keyPackage("another")
		let mls = SampleKeyPackages(named, another)
		let current = try alice.keyPackageRecord(of: named, counter: 2)
		var reading = reading
		#expect(reading.pinKeyPackage(from: [current], validatedBy: mls) != nil)

		let record = try replaced(current)
		#expect(
			read("named", from: [record], under: reading, by: mls)
				== usable(record, of: alice))
		#expect(
			read("another", from: [record], under: reading, by: mls) == .unresolvable)
	}

	@Test(
		"A replaced record is usable with a lower counter and format version than the pinned ones, and the same counter as another"
	)
	func acceptsReplacedRecord() throws {
		let old = try alice.keyPackage("old")
		let current = try alice.keyPackage("current")
		let mls = SampleKeyPackages(old, current)
		let currentRecord = try alice.keyPackageRecord(
			of: current, counter: 5, versions: [1, 3])
		var reading = reading
		#expect(reading.pinKeyPackage(from: [currentRecord], validatedBy: mls) != nil)

		for counter: UInt64 in [4, 5] {
			let record = try replaced(
				alice.keyPackageRecord(of: old, counter: counter, cid: "old"))
			#expect(
				read(
					"old", from: [try replaced(currentRecord), record],
					under: reading, by: mls) == usable(record, of: alice))
		}
	}

	@Test(
		"A KeyPackage of an earlier identity key is refused if the change from it was continuous, and unresolvable if not"
	)
	func refusesEarlierKeys() throws {
		let keyPackage = try alice.keyPackage("old")
		let mls = SampleKeyPackages(keyPackage)
		let record = try replaced(alice.keyPackageRecord(of: keyPackage))
		#expect(
			read("old", from: [record], under: reading, by: mls)
				== usable(record, of: alice))

		let successor = try alice.successor(seed: 2)
		let hop = try alice.hop(to: successor)
		let last = try successor.successor(seed: 3)
		for (key, hops) in [
			(successor, [hop]), (last, [hop, try successor.hop(to: last)]),
		] {
			let continuous = try readChange(to: key, through: hops, from: reading)
			#expect(continuous.acceptedPin != nil)
			#expect(
				read("old", from: [record], under: continuous, by: mls) == .refused)
		}

		let missingHop = try readChange(to: successor, from: reading)
		let otherLineage = try readChange(
			to: Identity(seed: Data(repeating: 9, count: 32)), from: reading)
		for discontinuous in [missingHop, otherLineage] {
			#expect(discontinuous.acceptedPin == nil)
			#expect(
				read("old", from: [record], under: discontinuous, by: mls)
					== .unresolvable)
		}
		let firstContact = KeyRecordReading(
			of: aliceDID, from: [try successor.keyRecord(through: [hop], at: 3)],
			comparedWith: nil)
		#expect(
			read("old", from: [record], under: firstContact, by: mls) == .unresolvable)
	}

	@Test(
		"A KeyPackage of an unknown identity key is unresolvable, and usable once the key record that has it is read"
	)
	func holdsForNewerKey() throws {
		let successor = try alice.successor(seed: 2)
		let otherLineage = try Identity(seed: Data(repeating: 9, count: 32))
		for (key, hops) in [
			(successor, [try alice.hop(to: successor)]), (otherLineage, []),
		] {
			let keyPackage = try key.keyPackage("new")
			let mls = SampleKeyPackages(keyPackage)
			let record = try replaced(key.keyPackageRecord(of: keyPackage))
			#expect(
				read("new", from: [record], under: reading, by: mls)
					== .unresolvable)
			let changed = try readChange(to: key, through: hops, from: reading)
			#expect(
				read("new", from: [record], under: changed, by: mls)
					== usable(record, of: key))
		}
	}

	@Test(
		"A KeyPackage that no record holds is unresolvable"
	)
	func holdsWithoutRecord() throws {
		let named = try alice.keyPackage("named")
		let another = try alice.keyPackage("another")
		let limited = try alice.keyPackage("limited", notAfter: 1)
		let mls = SampleKeyPackages(named, another, limited)
		let good = try replaced(alice.keyPackageRecord(of: named))
		let anotherRecord = try replaced(alice.keyPackageRecord(of: another))
		let withoutObjects = try replaced(alice.keyPackageRecord(of: named, objects: []))
		let unusable = try replaced(alice.keyPackageRecord(of: limited))

		#expect(read("named", from: [], under: reading, by: mls) == .unresolvable)
		for other in [anotherRecord, unusable] {
			#expect(
				read("named", from: [other], under: reading, by: mls)
					== .unresolvable)
		}
		#expect(
			read("named", from: [withoutObjects], under: reading, by: mls)
				== .unresolvable)
		#expect(
			read("named", from: [good], under: reading, by: SampleKeyPackages(another))
				== .unresolvable)
		#expect(
			read(
				"named", from: [anotherRecord, unusable, withoutObjects, good],
				under: reading, by: mls) == usable(good, of: alice))
	}

	@Test(
		"A record in another repository or at another suite's path, not validly signed or with a malformed relay counts as absent"
	)
	func ignoresInvalidRecords() throws {
		let named = try alice.keyPackage("named")
		let limited = try alice.keyPackage("limited", notAfter: 1)
		let mls = SampleKeyPackages(named, limited)
		let other = try alice.successor(seed: 2)
		let good = try alice.keyPackageRecord(of: named)
		let goodRecord = try replaced(good)
		let invalid: KeyValuePairs = [
			"repository": try alice.keyPackageRecord(of: named, in: bobDID),
			"copy in another repository": VerifiedRecord(
				good.record, in: bobDID, at: good.path, cid: good.cid,
				revision: good.revision),
			"suite": try alice.keyPackageRecord(of: named, at: .keyPackage(.suite0)),
			"other key": try other.keyPackageRecord(of: named),
			"changed counter": good.with(good.record.with(counter: 3)),
			"no signature": good.with(good.record.with(signatures: [:])),
			"counter out of range": try alice.keyPackageRecord(
				of: named, counter: 1 << 53),
			"relay": try alice.keyPackageRecord(of: named, relay: "192.0.2.1"),
		]
		for (fault, record) in invalid {
			let record = try replaced(record)
			#expect(
				read("named", from: [record], under: reading, by: mls)
					== .unresolvable, "\(fault)")
			for records in [[record, goodRecord], [goodRecord, record]] {
				#expect(
					read("named", from: records, under: reading, by: mls)
						== usable(goodRecord, of: alice), "\(fault)")
			}
		}

		for elsewhere in [
			try alice.keyPackageRecord(of: limited, in: bobDID),
			try alice.keyPackageRecord(of: limited, at: .keyPackage(.suite0)),
		] {
			#expect(
				read(
					"limited", from: [try replaced(elsewhere)], under: reading,
					by: mls) == .unresolvable)
		}
		#expect(
			ReplacedKeyPackageRecord(
				try alice.keyPackageRecord(of: named, at: .currentKey(.suite1)))
				== nil)
	}

	@Test(
		"A KeyPackage that no session can use, or whose credential the current key it names didn't sign, is refused"
	)
	func refusesUnusableKeyPackages() throws {
		let other = try Identity(seed: Data(repeating: 9, count: 32))
		let refused: KeyValuePairs = [
			"lifetime": try alice.keyPackage("named", notAfter: 1),
			"ciphersuite": try alice.keyPackage("named", cipherSuite: 0x0001),
			"capabilities": try alice.keyPackage("named", supporting: [1]),
			"credential type": try alice.keyPackage(
				"named", supporting: [1, 0xF001], credentialType: 1),
			"context": try alice.keyPackage(
				"named", credential: alice.leafCredential(in: .bundle(id: Data()))),
			"malformed credential": try alice.keyPackage("named", credential: Data()),
			"forged credential": try alice.keyPackage(
				"named",
				credential: other.forgedLeafCredential(naming: alice.descriptor)),
			"another leaf key": try alice.keyPackage(
				"named", credential: alice.leafCredential(for: Data("other".utf8))),
		]
		for (fault, keyPackage) in refused {
			let good = try alice.keyPackageRecord(of: keyPackage)
			for record in [good, good.with(good.record.with(counter: 3))] {
				#expect(
					read(
						"named", from: [try replaced(record)],
						under: reading, by: SampleKeyPackages(keyPackage))
						== .refused, "\(fault)")
			}
		}
	}

	@Test(
		"A Welcome is held while its initiator has no usable, endorsed or accepted key"
	)
	func holdsWithoutBinding() throws {
		let guarded = try Identity(seed: Data(repeating: 1, count: 32), authority: bobDID)
		let successor = try guarded.successor(seed: 2)
		let otherLineage = try Identity(seed: Data(repeating: 9, count: 32))
		let first = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try guarded.keyRecord(at: 3)],
				comparedWith: nil))

		for (key, hops) in [
			(successor, [try guarded.hop(to: successor)]), (otherLineage, []),
		] {
			let open = try readChange(to: key, through: hops, at: 3, from: first)
			let accepting: Pin
			switch open {
			case .unendorsed(_, _, let pin), .stale(let pin): accepting = pin
			default: accepting = try #require(nil)
			}
			let old = try guarded.keyPackage("old")
			let new = try key.keyPackage("new")
			let limited = try guarded.keyPackage("limited", notAfter: 1)
			let mls = SampleKeyPackages(old, new, limited)
			let records = [
				try replaced(guarded.keyPackageRecord(of: old)),
				try replaced(key.keyPackageRecord(of: new)),
				try replaced(guarded.keyPackageRecord(of: limited)),
			]
			for name in ["old", "new", "limited"] {
				for keyReading in [nil, open] {
					#expect(
						read(
							name, from: records, under: keyReading,
							by: mls) == .unresolvable)
				}
			}
			#expect(
				read(
					"new", from: records, under: .discontinuous(accepting),
					by: mls)
					== usable(records[1], of: key))
		}
	}

	@Test(
		"A stored record reads the same, and is refused once the identity key has a continuous successor"
	)
	func checksStoredRecordAgain() throws {
		let keyPackage = try alice.keyPackage("named")
		let mls = SampleKeyPackages(keyPackage)
		let record = try replaced(
			alice.keyPackageRecord(of: keyPackage, counter: 2, versions: [1, 3]))
		let successor = try alice.successor(seed: 2)
		let changed = try readChange(
			to: successor, through: [alice.hop(to: successor)], from: reading)

		let json = try JSONEncoder().encode(record)
		let cbor = try StrictCBOR.encode(record)
		for stored in [
			try JSONDecoder().decode(ReplacedKeyPackageRecord.self, from: json),
			try StrictCBOR.decode(ReplacedKeyPackageRecord.self, from: cbor),
		] {
			#expect(stored == record)
			#expect(
				read("named", from: [stored], under: reading, by: mls)
					== usable(record, of: alice))
			#expect(
				read("named", from: [stored], under: changed, by: mls) == .refused)
		}
	}
}
