import AtprotoTypes
import AtprotoTypesVerify
import Foundation
import GermConvenience

/// `com.atproto.repo.applyWrites`, with the writes and the output that this library uses.
enum ApplyWrites: Atproto.XRPC.Procedure {
	struct Id: Atproto.XRPC.EndpointId {
		static var nsid: Atproto.NSID { .init(string: "com.atproto.repo.applyWrites") }
	}
	typealias Parameters = Atproto.XRPC.EmptyParameters
	static var outputEncoding: HTTPContentType { .json }
	// An error that comes without a `message` ends as `ParseError.undecodable` instead.
	static var badRequestErrors: Set<String> { defaultErrors.union(["InvalidSwap"]) }

	struct Input: Atproto.XRPC.ProcedureInput {
		static var encoding: HTTPContentType { .json }
		static func encode(_ schema: Schema) throws -> Data? {
			try JSONEncoder().encode(schema)
		}

		struct Schema: Encodable, Sendable {
			let repo: Atproto.DID
			let writes: [Write]
			let swapCommit: Atproto.CID
		}
		let schema: Schema
	}

	struct Write: Encodable, Sendable {
		enum Action: String, Encodable, Sendable {
			case create = "com.atproto.repo.applyWrites#create"
			case update = "com.atproto.repo.applyWrites#update"
		}

		let action: Action
		let collection: String
		let rkey: String
		let value: LexiconJSON

		enum CodingKeys: String, CodingKey {
			case action = "$type"
			case collection, rkey, value
		}
	}

	typealias Output = Atproto.XRPC.EmptyOutput
}

/// `com.atproto.sync.getLatestCommit`.
enum GetLatestCommit: Atproto.XRPC.Request {
	struct Id: Atproto.XRPC.EndpointId {
		static var nsid: Atproto.NSID { .init(string: "com.atproto.sync.getLatestCommit") }
	}
	struct Parameters: QueryParametrizable {
		let did: Atproto.DID
		var queryItems: [URLQueryItem] { [.init(name: "did", value: did.rawValue)] }
	}
	static var outputEncoding: HTTPContentType { .json }
	static var badRequestErrors: Set<String> { defaultErrors }
	typealias Output = Lexicon.Com.Atproto.Repo.Defs.CommitMeta
}

/// `com.atproto.repo.listRecords` for any collection, with values of any form: one malformed record
/// doesn't fail its page.
enum ListRecords: Atproto.XRPC.Request {
	typealias Id = Lexicon.Com.Atproto.Repo.ListRecordsNSID
	struct Parameters: QueryParametrizable {
		let repo: Atproto.DID
		let collection: String
		let cursor: String?
		var queryItems: [URLQueryItem] {
			[
				.init(name: "repo", value: repo.rawValue),
				.init(name: "collection", value: collection),
				.init(name: "limit", value: "100"),
			] + (cursor.map { [.init(name: "cursor", value: $0)] } ?? [])
		}
	}
	static var outputEncoding: HTTPContentType { .json }
	static var badRequestErrors: Set<String> { defaultErrors }

	struct Output: Decodable, Sendable {
		struct Record: Decodable, Sendable {
			let uri: Atproto.ATURI
			let value: LexiconJSON
		}
		let cursor: String?
		let records: [Record]
	}
}

/// A value of the atproto data model in its JSON form, where bytes are a `$bytes` object.
///
/// Links stay the `$link` objects they are in JSON.
struct LexiconJSON: Codable, Sendable {
	let value: DAGCBORValue

	init(_ value: DAGCBORValue) {
		self.value = value
	}

	init(from decoder: any Decoder) throws {
		if let bytes = try? Atproto.Primitive.Bytes(from: decoder) {
			value = .bytes(bytes.bytes)
			return
		}
		let container = try decoder.singleValueContainer()
		if container.decodeNil() {
			value = .null
		} else if let bool = try? container.decode(Bool.self) {
			value = .bool(bool)
		} else if let integer = try? container.decode(Int64.self) {
			value = .integer(integer)
		} else if let float = try? container.decode(Double.self) {
			value = .float(float)
		} else if let string = try? container.decode(String.self) {
			value = .string(string)
		} else if let array = try? container.decode([Self].self) {
			value = .array(array.map(\.value))
		} else {
			value = .map(
				try container.decode([String: Self].self)
					.map { (key: $0.key, value: $0.value.value) })
		}
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.singleValueContainer()
		switch value {
		case .null: try container.encodeNil()
		case .bool(let bool): try container.encode(bool)
		case .integer(let integer): try container.encode(integer)
		case .float(let float): try container.encode(float)
		case .bytes(let bytes):
			try container.encode(Atproto.Primitive.Bytes(bytes: bytes))
		case .string(let string): try container.encode(string)
		case .array(let array): try container.encode(array.map(Self.init))
		case .map(let entries):
			try container.encode(
				Dictionary(
					uniqueKeysWithValues: entries.map {
						($0.key, Self($0.value))
					}))
		case .link(let link):
			try container.encode(Atproto.Primitive.Link(link: link.atprotoCID))
		}
	}
}
