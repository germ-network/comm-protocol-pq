import AtprotoTypes
import AtprotoTypesVerify
import CommProtocol
import Foundation
import Testing

@testable import CommProtocolAtproto

struct RecordMappingTests {
	@Test("A written record has the type and exactly the fields that its lexicon requires")
	func writesLexiconFields() throws {
		Issue.record("unimplemented")
	}

	@Test("A record that is written and read, as DAG-CBOR or as JSON, is the same")
	func roundTrips() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Every signature field counts, also those of unknown versions, and no other name does"
	)
	func readsSignatureFields() throws {
		let fields: [(String, DAGCBORValue)] = [
			("sigV1", .bytes(Data([1]))), ("sigV2", .bytes(Data([2]))),
			("sigV10", .bytes(Data([3]))), ("sigV65535", .bytes(Data([4]))),
			("sigV", .bytes(Data([5]))), ("sigV0", .bytes(Data([5]))),
			("sigV01", .bytes(Data([5]))), ("sigV+1", .bytes(Data([5]))),
			("sigV-1", .bytes(Data([5]))), ("sigV65536", .bytes(Data([5]))),
			("sigV1a", .bytes(Data([5]))), ("sigv3", .bytes(Data([5]))),
			("asigV3", .bytes(Data([5]))), ("sigV\u{FF13}", .bytes(Data([5]))),
		]
		let signatures: [UInt16: Data] = [
			1: Data([1]), 2: Data([2]), 10: Data([3]), 65535: Data([4]),
		]
		func signed(_ record: DAGCBORValue) -> DAGCBORValue {
			fields.reduce(record) { $0.setting($1.0, to: $1.1) }
		}
		#expect(
			DAGCBORValue.map(fields).signatureFields
				== signatures.mapValues(DAGCBORValue.bytes))
		#expect(DAGCBORValue.string("sigV1").signatureFields.isEmpty)
		#expect(
			CurrentKeyRecord(dataModel: signed(SampleRecord.currentKey))?.signatures
				== signatures)
		#expect(
			KeyPackageRecord(dataModel: signed(SampleRecord.keyPackage))?.signatures
				== signatures)
	}

	@Test("A record with a missing field, or one of another type, is malformed")
	func refusesMalformedRecords() throws {
		func check<Record>(
			_ read: (DAGCBORValue) -> Record?, _ sample: DAGCBORValue,
			_ fields: [String]
		) {
			#expect(read(sample) != nil)
			#expect(read(.null) == nil)
			for field in fields {
				#expect(read(sample.setting(field, to: nil)) == nil, "no \(field)")
				#expect(
					read(sample.setting(field, to: .bool(true))) == nil,
					"\(field)")
			}
		}
		check(
			CurrentKeyRecord.init(dataModel:), SampleRecord.currentKey,
			["identityDescriptor", "succession", "did", "counter"])
		check(
			KeyPackageRecord.init(dataModel:), SampleRecord.keyPackage,
			["keyPackage", "objects", "relay", "counter"])
		check(BlueskyPolicyRecord.init(dataModel:), SampleRecord.blueskyPolicy, ["policy"])
		check(AuthorityRecord.init(dataModel:), SampleRecord.authority, ["did", "proofs"])

		let hop = DAGCBORValue.map([
			("from", .bytes(Data([1]))), ("proof", .bytes(Data([2]))),
		])
		for malformed in [
			.bytes(Data([1])), hop.setting("from", to: nil),
			hop.setting("proof", to: nil),
			hop.setting("from", to: .string("")), hop.setting("proof", to: .string("")),
		] as [DAGCBORValue] {
			#expect(
				CurrentKeyRecord(
					dataModel: SampleRecord.currentKey.setting(
						"succession", to: .array([hop, malformed]))) == nil)
		}
		let mixed = DAGCBORValue.array([.bytes(Data([1])), .string("")])
		#expect(
			KeyPackageRecord(
				dataModel: SampleRecord.keyPackage.setting("objects", to: mixed))
				== nil)
		#expect(
			AuthorityRecord(
				dataModel: SampleRecord.authority.setting("proofs", to: mixed))
				== nil)
		// The known signatures cover which others are there, so none can be passed over.
		for field in ["sigV1", "sigV2"] {
			#expect(
				CurrentKeyRecord(
					dataModel: SampleRecord.currentKey.setting(
						field, to: .string("")))
					== nil)
			#expect(
				KeyPackageRecord(
					dataModel: SampleRecord.keyPackage.setting(
						field, to: .string("")))
					== nil)
		}
	}

	@Test("A record with a negative counter or an empty DID is malformed")
	func refusesUnrepresentableFields() throws {
		let negative = DAGCBORValue.integer(-1)
		#expect(
			CurrentKeyRecord(
				dataModel: SampleRecord.currentKey.setting("counter", to: negative))
				== nil)
		#expect(
			KeyPackageRecord(
				dataModel: SampleRecord.keyPackage.setting("counter", to: negative))
				== nil)
		#expect(
			CurrentKeyRecord(
				dataModel: SampleRecord.currentKey.setting("did", to: .string("")))
				== nil)
		#expect(
			AuthorityRecord(
				dataModel: SampleRecord.authority.setting("did", to: .string("")))
				== nil)

		let highest = SampleRecord.currentKey.setting("counter", to: .integer(.max))
		#expect(CurrentKeyRecord(dataModel: highest)?.counter == 9_223_372_036_854_775_807)
	}

	@Test("A record without a version-1 signature is read, for its signature check to refuse")
	func readsUnsignedRecord() throws {
		let newer = DAGCBORValue.bytes(Data([1]))
		for (signature, signatures) in [(nil, [:]), (newer, [2: Data([1])])]
			as [(DAGCBORValue?, [UInt16: Data])]
		{
			let currentKey = CurrentKeyRecord(
				dataModel: SampleRecord.currentKey.setting("sigV1", to: nil)
					.setting("sigV2", to: signature))
			#expect(currentKey?.counter == 41)
			#expect(currentKey?.signatures == signatures)
			let keyPackage = KeyPackageRecord(
				dataModel: SampleRecord.keyPackage.setting("sigV1", to: nil)
					.setting("sigV2", to: signature))
			#expect(keyPackage?.counter == 42)
			#expect(keyPackage?.signatures == signatures)
		}
	}

	@Test("Fields that no known signature covers are ignored")
	func ignoresUnknownFields() throws {
		func check<Record: Equatable>(
			_ read: (DAGCBORValue) -> Record?, _ sample: DAGCBORValue
		) {
			#expect(read(sample) != nil)
			#expect(read(sample.setting("added", to: .string("x"))) == read(sample))
			#expect(read(sample.setting("$type", to: nil)) == read(sample))
		}
		check(CurrentKeyRecord.init(dataModel:), SampleRecord.currentKey)
		check(KeyPackageRecord.init(dataModel:), SampleRecord.keyPackage)
		check(BlueskyPolicyRecord.init(dataModel:), SampleRecord.blueskyPolicy)
		check(AuthorityRecord.init(dataModel:), SampleRecord.authority)
	}
}
