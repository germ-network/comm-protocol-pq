import AtprotoTypes
import AtprotoTypesVerify
import CommProtocol
import Foundation
import GermConvenience

/// `com.atproto.repo.applyWrites`, with the writes and the output that this library uses.
enum ApplyWrites: Atproto.XRPC.Procedure {
	struct Id: Atproto.XRPC.EndpointId {
		static var nsid: Atproto.NSID { .init(string: "com.atproto.repo.applyWrites") }
	}
	typealias Parameters = Atproto.XRPC.EmptyParameters
	static var outputEncoding: HTTPContentType { .json }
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

	struct Output: Decodable, Sendable {}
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
		fatalError("unimplemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("unimplemented")
	}
}
