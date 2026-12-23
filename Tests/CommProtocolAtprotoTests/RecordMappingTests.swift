import AtprotoTypes
import AtprotoTypesVerify
import AtprotoTypesVerifyMocks
import CommProtocol
import Foundation
import Testing

@testable import CommProtocolAtproto

struct RecordMappingTests {
	private let currentKey = CurrentKeyRecord(
		identityDescriptor: Data([1, 2, 3]),
		succession: [
			.init(from: Data([4]), proof: Data([5, 6])),
			.init(from: Data(), proof: Data([7])),
		],
		did: DID("did:web:Key.example")!, counter: 9_007_199_254_740_991,
		signatures: [1: Data([8, 9, 10, 11])])
	private let keyPackage = KeyPackageRecord(
		keyPackage: Data([12]), objects: [Data([13, 14]), Data()], relay: "relay.example",
		counter: 0, signatures: [1: Data([0xff, 0xfe, 0xfd])])

	/// The definitions in the lexicon of `collection`.
	private func definitions(_ collection: String) throws -> [String: Any] {
		let name = try #require(collection.split(separator: ".").last)
		let file = URL(filePath: #filePath).deletingLastPathComponent()
			.appending(
				path: "../../lexicons/lexicon/placeholder/messaging/\(name).json"
			)
			.standardized
		let lexicon = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
		let object = try #require(lexicon as? [String: Any])
		#expect(object["id"] as? String == collection)
		return try #require(object["defs"] as? [String: Any])
	}

	/// Expects `value` to have the fields that `object`, a lexicon's `object` type, requires, and
	/// no others but those it defines, each of its type, and those of `added`.
	private func expect(
		_ value: DAGCBORValue, toFit object: Any?, in definitions: [String: Any],
		added: Set<String> = []
	) throws {
		let object = try #require(object as? [String: Any])
		let properties = try #require(object["properties"] as? [String: [String: Any]])
		guard case .map(let fields) = value else {
			Issue.record("not an object")
			return
		}
		#expect(fields.map(\.key).count == Set(fields.map(\.key)).count)
		let keys = Set(fields.map(\.key))
		#expect(keys.isSuperset(of: try #require(object["required"] as? [String])))
		#expect(keys.isSubset(of: added.union(properties.keys)))
		for (key, field) in fields where !added.contains(key) {
			let property = try #require(properties[key])
			try expect(field, toBe: property, in: definitions)
			for element in field.arrayValue ?? [] {
				try expect(
					element,
					toBe: try #require(property["items"] as? [String: Any]),
					in: definitions)
			}
		}
	}

	private func expect(
		_ value: DAGCBORValue, toBe type: [String: Any], in definitions: [String: Any]
	) throws {
		switch type["type"] as? String {
		case "bytes": #expect(value.bytesValue != nil)
		case "string": #expect(value.stringValue != nil)
		case "integer": #expect(value.integerValue != nil)
		case "array": #expect(value.arrayValue != nil)
		case "ref":
			let name = try #require(type["ref"] as? String).dropFirst()
			try expect(value, toFit: definitions[String(name)], in: definitions)
		default: Issue.record("unexpected type \(type)")
		}
	}
	@Test("A written record has its type and the fields of its lexicon, with all it requires")
	func writesLexiconFields() throws {
		for (collection, record) in [
			("lexicon.placeholder.messaging.currentKey", currentKey.dataModel),
			("lexicon.placeholder.messaging.keyPackage", keyPackage.dataModel),
		] {
			#expect(record["$type"] == .string(collection))
			let definitions = try definitions(collection)
			let main = try #require(definitions["main"] as? [String: Any])
			try expect(record, toFit: main["record"], in: definitions, added: ["$type"])
		}
	}

	@Test("A record that is written and read, as DAG-CBOR or as JSON, is the same")
	func roundTrips() throws {
		func check<Record: Equatable>(
			_ record: Record, _ value: DAGCBORValue, _ read: (DAGCBORValue) -> Record?
		) throws {
			#expect(
				try read(DAGCBORDecoder.decode(DAGCBOREncoder.encode(value)))
					== record)
			let json = try JSONEncoder().encode(LexiconJSON(value))
			let decoded = try JSONDecoder.atproto.decode(LexiconJSON.self, from: json)
			#expect(read(decoded.value) == record)
		}
		try check(currentKey, currentKey.dataModel, CurrentKeyRecord.init(dataModel:))
		try check(keyPackage, keyPackage.dataModel, KeyPackageRecord.init(dataModel:))

		let json = """
			{"array":[null,true,0,-1,1.5,"1","",[],{}],"bytes":{"$bytes":"AQIDBA"},
			"link":{"$link":"\(try RepoFixture.block(.null).cid.rawValue)"},
			"notBytes":{"$bytes":1}}
			"""
		let value = try JSONDecoder.atproto.decode(LexiconJSON.self, from: Data(json.utf8))
			.value
		#expect(
			value["array"]
				== .array([
					.null, .bool(true), .integer(0), .integer(-1), .float(1.5),
					.string("1"), .string(""), .array([]), .map([]),
				]))
		#expect(value["bytes"] == .bytes(Data([1, 2, 3, 4])))
		let encoded = try JSONEncoder().encode(LexiconJSON(value))
		#expect(
			try sortedJSON(JSONSerialization.jsonObject(with: encoded))
				== sortedJSON(JSONSerialization.jsonObject(with: Data(json.utf8))))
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
