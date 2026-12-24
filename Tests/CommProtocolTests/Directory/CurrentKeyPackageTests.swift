import Foundation
import Testing

@testable import CommProtocol

struct CurrentKeyPackageTests {
	private let alice: Identity
	/// Alice's key at first contact.
	private let firstReading: KeyRecordReading
	/// The same with a KeyPackage record pinned at counter 1.
	private let reading: KeyRecordReading

	init() throws {
		alice = try Identity(seed: Data(repeating: 1, count: 32))
		firstReading = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try alice.keyRecord(at: 3)], comparedWith: nil)
		)
		var pin = try #require(firstReading.acceptedPin)
		pin.keyPackageRecord = .init(counter: 1, cid: "KeyPackage record 1")
		reading = .accepted(pin)
	}

	/// Expects each record to give no KeyPackage and to leave `reading` as it is.
	private func expectUnusable(
		_ records: KeyValuePairs<String, VerifiedRecord<KeyPackageRecord>>,
		under reading: KeyRecordReading, by mls: SampleKeyPackages,
		sourceLocation: SourceLocation = #_sourceLocation
	) {
		for (fault, record) in records {
			var after = reading
			#expect(
				after.pinKeyPackage(from: [record], validatedBy: mls) == nil,
				"\(fault)", sourceLocation: sourceLocation)
			#expect(after == reading, "\(fault)", sourceLocation: sourceLocation)
		}
	}

	/// Expects `record` to give its KeyPackage, and `reading` to take over its counter, CID and
	/// `formatVersion` and nothing else.
	private func expectUsable(
		_ record: VerifiedRecord<KeyPackageRecord>, of identity: Identity,
		under reading: KeyRecordReading, by mls: SampleKeyPackages,
		formatVersion: UInt16 = 1, sourceLocation: SourceLocation = #_sourceLocation
	) throws {
		var after = reading
		#expect(
			after.pinKeyPackage(from: [record], validatedBy: mls)
				== CurrentKeyPackage(
					descriptor: identity.descriptor,
					reference: SlimKeyPackageRef(record.record.keyPackage),
					record: record.record), sourceLocation: sourceLocation)

		func moved(_ pin: Pin) -> Pin {
			var pin = pin
			pin.keyPackageRecord = .init(
				counter: record.record.counter, cid: record.cid)
			pin.formatVersion = formatVersion
			return pin
		}
		let expected: KeyRecordReading =
			switch reading {
			case .accepted(let pin): .accepted(moved(pin))
			case .discontinuous(let pin): .discontinuous(moved(pin))
			default: try #require(nil)
			}
		#expect(after == expected, sourceLocation: sourceLocation)
	}

	/// Expects a record of `keyPackages`, each with one fault, to be unusable, and one of a
	/// KeyPackage with none to be usable.
	private func expectUnusable(
		_ keyPackages: KeyValuePairs<String, KeyPackageContents>,
		sourceLocation: SourceLocation = #_sourceLocation
	) throws {
		let good = try alice.keyPackage("good")
		try expectUsable(
			alice.keyPackageRecord(of: good, counter: 2), of: alice, under: reading,
			by: SampleKeyPackages(good), sourceLocation: sourceLocation)
		for (fault, keyPackage) in keyPackages {
			expectUnusable(
				[fault: try alice.keyPackageRecord(of: keyPackage, counter: 2)],
				under: reading, by: SampleKeyPackages(keyPackage),
				sourceLocation: sourceLocation)
		}
	}

	@Test(
		"A valid record is read, and its counter, CID and format version are pinned"
	)
	func readsCurrentKeyPackage() throws {
		let keyPackage = try alice.keyPackage("good")
		let mls = SampleKeyPackages(keyPackage)
		let record = try alice.keyPackageRecord(
			of: keyPackage, counter: 7, versions: [1, 3], cid: "a")
		try expectUsable(
			record, of: alice, under: firstReading, by: mls, formatVersion: 3)

		var reading = firstReading
		let read = reading.pinKeyPackage(from: [record], validatedBy: mls)
		#expect(read?.relay == "relay.example.com")
		#expect(reading.acceptedPin?.keyPackageRecord == .init(counter: 7, cid: "a"))
		#expect(reading.acceptedPin?.formatVersion == 3)
	}

	@Test(
		"After a discontinuous change the KeyPackage is read under the new key"
	)
	func readsAfterDiscontinuousChange() throws {
		let other = try Identity(seed: Data(repeating: 9, count: 32))
		let changed = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try other.keyRecord(at: 4)],
				comparedWith: reading.acceptedPin))
		guard case .discontinuous = changed else {
			Issue.record("Not discontinuous")
			return
		}
		let old = try alice.keyPackage("old")
		let new = try other.keyPackage("new")
		let mls = SampleKeyPackages(old, new)
		try expectUsable(
			other.keyPackageRecord(of: new), of: other, under: changed, by: mls)
		expectUnusable(
			["old key": try alice.keyPackageRecord(of: old, counter: 2)],
			under: changed, by: mls)
	}

	@Test(
		"A record in another repository or path, not signed by the current key, or with a counter out of range is unusable"
	)
	func rejectsRecordsNotOfTheKey() throws {
		let keyPackage = try alice.keyPackage("good")
		let another = try alice.keyPackage("another")
		let mls = SampleKeyPackages(keyPackage, another)
		let other = try alice.successor(seed: 2)
		let good = try alice.keyPackageRecord(of: keyPackage, counter: 2)
		let highest: UInt64 = 1 << 53 - 1
		expectUnusable(
			[
				"repository": try alice.keyPackageRecord(
					of: keyPackage, counter: 2, in: bobDID),
				"copy in another repository": VerifiedRecord(
					good.record, in: bobDID, at: good.path, cid: good.cid,
					revision: good.revision),
				"suite": try alice.keyPackageRecord(
					of: keyPackage, counter: 2, at: .keyPackage(.suite0)),
				"collection": try alice.keyPackageRecord(
					of: keyPackage, counter: 2, at: .currentKey(.suite1)),
				"other key": try other.keyPackageRecord(of: keyPackage, counter: 2),
				"changed counter": good.with(good.record.with(counter: 3)),
				"no signature": good.with(good.record.with(signatures: [:])),
				"signature for another KeyPackage": good.with(
					KeyPackageRecord(
						keyPackage: another.reference.bytes,
						objects: good.record.objects,
						relay: good.record.relay, counter: 2,
						signatures: good.record.signatures)),
				"counter out of range": try alice.keyPackageRecord(
					of: keyPackage, counter: highest + 1),
			], under: reading, by: mls)
		for control in [
			good, try alice.keyPackageRecord(of: keyPackage, counter: highest),
		] {
			try expectUsable(control, of: alice, under: reading, by: mls)
		}
	}

	@Test(
		"A KeyPackage that MLS finds invalid, or whose objects are missing, is unusable"
	)
	func rejectsInvalidKeyPackages() throws {
		let valid = try alice.keyPackage("valid")
		let invalid = try alice.keyPackage("invalid")
		let mls = SampleKeyPackages(valid)
		expectUnusable(
			[
				"invalid": try alice.keyPackageRecord(of: invalid, counter: 2),
				"no objects": try alice.keyPackageRecord(
					of: valid, objects: [], counter: 2),
			], under: reading, by: mls)
		try expectUsable(
			alice.keyPackageRecord(of: valid, counter: 2), of: alice, under: reading,
			by: mls)
	}

	@Test(
		"A lifetime other than the full range is refused"
	)
	func rejectsLimitedLifetimes() throws {
		try expectUnusable([
			"late start": alice.keyPackage("a", notBefore: 1),
			"early end": alice.keyPackage("b", notAfter: .max - 1),
			"empty": alice.keyPackage("c", notAfter: 0),
		])
	}

	@Test(
		"A ciphersuite other than 0x0021 is refused"
	)
	func rejectsOtherCiphersuites() throws {
		try expectUnusable([
			"0x0001": alice.keyPackage("a", cipherSuite: 0x0001),
			"0x0020": alice.keyPackage("b", cipherSuite: 0x0020),
			"0x0022": alice.keyPackage("c", cipherSuite: 0x0022),
		])
	}

	@Test(
		"Capabilities without the credential type that a session requires are refused"
	)
	func rejectsMissingCapabilities() throws {
		try expectUnusable([
			"none": alice.keyPackage("a", supporting: []),
			"others": alice.keyPackage("b", supporting: [1, 0xF000, 0xF002]),
		])
		let more = try alice.keyPackage("more", supporting: [1, 0xF001, 0xF002])
		try expectUsable(
			alice.keyPackageRecord(of: more, counter: 2), of: alice, under: reading,
			by: SampleKeyPackages(more))
	}

	@Test(
		"A leaf credential of another type, context, key algorithm, leaf key or identity key is refused, as is a malformed one"
	)
	func rejectsOtherCredentials() throws {
		let types: Set<UInt16> = [1, 0xF001, 0xF002]
		let credential = try alice.leafCredential()
		let otherKey = try Identity(seed: Data(repeating: 9, count: 32))
		let otherDescriptor = try Identity(
			seed: Data(repeating: 1, count: 32), authority: bobDID)

		var extended = credential + [5, 0]
		#expect(extended.first == 0xa4)
		extended[0] = 0xa5

		try expectUnusable([
			"basic type": alice.keyPackage(
				"a", supporting: types, credentialType: 1),
			"another suite's type": alice.keyPackage(
				"b", supporting: types, credentialType: 0xF002),
			"1:1 context": alice.keyPackage(
				"c",
				credential: alice.leafCredential(in: .oneToOne(groupID: Data()))),
			"bundle context": alice.keyPackage(
				"d", credential: alice.leafCredential(in: .bundle(id: Data()))),
			"Ed25519 leaf key": alice.keyPackage(
				"e", credential: alice.leafCredential(scheme: 0x0807)),
			"ML-DSA-44 leaf key": alice.keyPackage(
				"f", credential: alice.leafCredential(scheme: 0x0904)),
			"another leaf key": alice.keyPackage(
				"g", credential: alice.leafCredential(for: Data("other".utf8))),
			"another identity key": alice.keyPackage(
				"h", credential: otherKey.leafCredential()),
			"another descriptor of the key": alice.keyPackage(
				"i", credential: otherDescriptor.leafCredential()),
			"forged": alice.keyPackage(
				"j",
				credential: otherKey.forgedLeafCredential(naming: alice.descriptor)),
			"unknown field": alice.keyPackage("m", credential: extended),
			"trailing byte": alice.keyPackage("k", credential: credential + [0]),
			"empty": alice.keyPackage("l", credential: Data()),
		])
	}

	@Test(
		"A relay that is not a hostname makes the record unusable"
	)
	func rejectsMalformedRelays() throws {
		let keyPackage = try alice.keyPackage("good")
		let mls = SampleKeyPackages(keyPackage)
		let longLabel = String(repeating: "a", count: 63)
		let longest = [longLabel, longLabel, longLabel, String(repeating: "b", count: 61)]
			.joined(separator: ".")
		#expect(longest.utf8.count == 253)

		for relay in [
			"", ".", "relay..example", ".relay.example", "relay.example.",
			"-relay.example", "relay-.example", "relay.-example", "relay.example-",
			"relay_1.example", "relay.example:443", "https://relay.example",
			"relay.example/path", "user@relay.example", "relay .example",
			"relay.example\n", "relay.example\0", "relay.ex\u{E4}mple",
			"relay.example\u{FF11}", "192.0.2.1", "relay.1", "[2001:db8::1]",
			longLabel + "a.example", longest + "b",
		] {
			expectUnusable(
				[
					relay: try alice.keyPackageRecord(
						of: keyPackage, relay: relay, counter: 2)
				], under: reading, by: mls)
		}
		for relay in [
			"relay.example", "RELAY.Example", "localhost", "1.2.3.example",
			"3com.example",
			"a--b.xn--p1ai", "relay.a1", "relay.1a", longLabel + ".example", longest,
		] {
			try expectUsable(
				alice.keyPackageRecord(of: keyPackage, relay: relay, counter: 2),
				of: alice, under: reading, by: mls)
		}
	}

	@Test(
		"A lower counter, or an equal one on another record, is refused against the stored pin, and the pinned record is read again"
	)
	func rejectsReplayedCounters() throws {
		let keyPackage = try alice.keyPackage("good")
		let mls = SampleKeyPackages(keyPackage)
		func record(_ counter: UInt64, cid: String) throws
			-> VerifiedRecord<KeyPackageRecord>
		{
			try alice.keyPackageRecord(of: keyPackage, counter: counter, cid: cid)
		}
		var first = firstReading
		#expect(
			first.pinKeyPackage(from: [try record(5, cid: "a")], validatedBy: mls)
				!= nil)

		let second = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try alice.keyRecord(at: 3)],
				comparedWith: first.acceptedPin))
		expectUnusable(
			[
				"lower": try record(4, cid: "b"),
				"lower, same CID": try record(4, cid: "a"),
				"equal": try record(5, cid: "b"),
			], under: second, by: mls)
		try expectUsable(record(5, cid: "a"), of: alice, under: second, by: mls)
		try expectUsable(record(6, cid: "b"), of: alice, under: second, by: mls)
	}

	@Test(
		"A format version below the pinned one is refused"
	)
	func rejectsVersionDowngrade() throws {
		let keyPackage = try alice.keyPackage("good")
		let mls = SampleKeyPackages(keyPackage)
		func record(_ versions: [UInt16]) throws -> VerifiedRecord<KeyPackageRecord> {
			try alice.keyPackageRecord(of: keyPackage, counter: 2, versions: versions)
		}
		var pin = try #require(reading.acceptedPin)
		pin.formatVersion = 3
		let reading = KeyRecordReading.accepted(pin)
		expectUnusable(
			["1": try record([1]), "1 and 2": try record([1, 2])], under: reading,
			by: mls)
		for version: UInt16 in [3, 4] {
			try expectUsable(
				record([1, version]), of: alice, under: reading, by: mls,
				formatVersion: version)
		}
	}

	@Test(
		"No KeyPackage is read while the key is unendorsed or stale"
	)
	func readsNothingWithoutBinding() throws {
		let guarded = try Identity(seed: Data(repeating: 1, count: 32), authority: bobDID)
		let successor = try guarded.successor(seed: 2)
		let otherLineage = try Identity(seed: Data(repeating: 9, count: 32))
		let pin = try #require(
			KeyRecordReading(
				of: aliceDID, from: [try guarded.keyRecord(at: 3)],
				comparedWith: nil)?.acceptedPin)
		let old = try guarded.keyPackage("old")

		for (key, hops) in [
			(successor, [try guarded.hop(to: successor)]), (otherLineage, []),
		] {
			let keyRecord = try key.keyRecord(through: hops, counter: 2, at: 3)
			let reading = try #require(
				KeyRecordReading(
					of: aliceDID, from: [keyRecord], comparedWith: pin))
			let accepting: Pin
			switch reading {
			case .unendorsed(_, _, let pin), .stale(let pin): accepting = pin
			default: accepting = try #require(nil)
			}
			let new = try key.keyPackage("new")
			let mls = SampleKeyPackages(old, new)
			let record = try key.keyPackageRecord(of: new, counter: 2)
			expectUnusable(
				[
					"new key": record,
					"old key": try guarded.keyPackageRecord(
						of: old, counter: 2),
				], under: reading, by: mls)

			let accepted = try #require(
				KeyRecordReading(
					of: aliceDID, from: [keyRecord], comparedWith: accepting))
			try expectUsable(record, of: key, under: accepted, by: mls)
		}
	}

	@Test(
		"The highest counter is read, in any order, and an unusable record with a higher one neither hides it nor moves the pin"
	)
	func takesHighestCounter() throws {
		let good = try alice.keyPackage("good")
		let limited = try alice.keyPackage("limited", notAfter: 1)
		let mls = SampleKeyPackages(good, limited)
		let lower = try alice.keyPackageRecord(of: good, counter: 2, revision: 7)
		let higher = try alice.keyPackageRecord(of: good, counter: 3, revision: 3)
		let sameCounter = try alice.keyPackageRecord(
			of: good, counter: 3, cid: "z", revision: 2)
		let unusable = try alice.keyPackageRecord(
			of: limited, counter: 4, versions: [1, 3])
		for records in [
			[lower, higher, sameCounter, unusable],
			[unusable, sameCounter, higher, lower],
			[sameCounter, higher, unusable, lower],
			[higher, lower, unusable, sameCounter],
		] {
			var reading = reading
			let read = reading.pinKeyPackage(from: records, validatedBy: mls)
			#expect(read?.record == higher.record)
			#expect(
				reading.acceptedPin?.keyPackageRecord
					== .init(counter: 3, cid: higher.cid))
			#expect(reading.acceptedPin?.formatVersion == 1)
		}
	}

	@Test(
		"The counter carries on over a succession, and starts again with a new lineage"
	)
	func countsPerLineage() throws {
		var pin = try #require(reading.acceptedPin)
		pin.keyPackageRecord = .init(counter: 5, cid: "pinned")
		func readChange(
			to identity: Identity, through hops: [SuccessionHop]
		) throws -> KeyRecordReading {
			try #require(
				KeyRecordReading(
					of: aliceDID,
					from: [
						try identity.keyRecord(
							through: hops, counter: 2, at: 4)
					],
					comparedWith: pin))
		}

		let successor = try alice.successor(seed: 2)
		let succeeded = try readChange(to: successor, through: [alice.hop(to: successor)])
		let next = try successor.keyPackage("next")
		let mls = SampleKeyPackages(next)
		expectUnusable(
			["equal": try successor.keyPackageRecord(of: next, counter: 5)],
			under: succeeded, by: mls)
		try expectUsable(
			successor.keyPackageRecord(of: next, counter: 6), of: successor,
			under: succeeded, by: mls)

		let other = try Identity(seed: Data(repeating: 9, count: 32))
		let first = try other.keyPackage("first")
		try expectUsable(
			other.keyPackageRecord(of: first, counter: 1), of: other,
			under: readChange(to: other, through: []), by: SampleKeyPackages(first))
	}
}
