import AtprotoClient
import AtprotoTypes
import AtprotoTypesVerify
import CommProtocol
import Foundation

extension Atproto.XRPC.AuthCallable {
	/// Reads the account's directory records from its PDS, and writes a plan made over them in one
	/// atomic `com.atproto.repo.applyWrites`.
	///
	/// If this throws `RepositoryError`, nothing was written. After another error from the call,
	/// the write may have succeeded.
	///
	/// - Parameter plan: Returns the plan to write over the records it is given, and stores the
	///   plan's `counters` first. The records come without a proof, so use them for nothing else.
	/// - Throws: `RepositoryError.repositoryChanged` if anything in the repository changed after
	///   it was read: call this again, to plan over what it holds now.
	///   `RepositoryError.didMismatch` if the plan's key is for another DID. An error from
	///   `plan` or from a call.
	public nonisolated(nonsending) func writeDirectoryRecords(
		planning plan: (PublishedRecords) async throws -> RecordWritePlan
	) async throws {
		let repository = try await OwnRepository(readingFrom: self)
		let input = try repository.input(
			writing: try await plan(repository.records), to: did)
		do {
			_ = try await call(ApplyWrites.self, input: input)
		} catch Atproto.XRPC.ParseError.xrpcError(_, let response)
			where response.error == "InvalidSwap"
		{
			throw RepositoryError.repositoryChanged
		}
	}

	/// Every record of a collection in the account's repository, with its record key.
	fileprivate func records(
		in collection: String
	) async throws -> [(key: String, value: DAGCBORValue)] {
		var records: [(key: String, value: DAGCBORValue)] = []
		var cursor: String?
		repeat {
			let page = try await call(
				ListRecords.self,
				parameters: .init(repo: did, collection: collection, cursor: cursor)
			)
			records += page.records.map {
				(key: $0.uri.recordKey?.rawValue ?? "", value: $0.value.value)
			}
			// A PDS may give a cursor after the last record too.
			cursor = page.records.isEmpty ? nil : page.cursor
		} while cursor != nil
		return records
	}
}

/// The directory records in the account's own repository, as they were read before a write.
struct OwnRepository {
	let records: PublishedRecords
	/// Every path that a plan can write and that holds a record, well formed or not.
	let occupiedPaths: Set<RecordPath>
	/// The commit that was current before `records` were read.
	let commit: Atproto.CID

	/// Reads the records of the account that `session` is signed in to.
	init(readingFrom session: some Atproto.XRPC.AuthCallable) async throws {
		commit = try await session.call(
			GetLatestCommit.self, parameters: .init(did: session.did)
		).cid

		var occupiedPaths: Set<RecordPath> = []
		var omitsNewerRecords = false
		func read<Record>(
			_ path: (ProtocolSuite) -> RecordPath, decode: (DAGCBORValue) -> Record?
		) async throws -> [ProtocolSuite: Record] {
			var records: [ProtocolSuite: Record] = [:]
			for (key, value) in try await session.records(in: path(.suite1).collection)
			{
				let number = UInt16(key).flatMap { String($0) == key ? $0 : nil }
				let suite = number.flatMap(ProtocolSuite.init(rawValue:))
				let record = suite.flatMap { _ in decode(value) }
				if let suite {
					occupiedPaths.insert(path(suite))
					records[suite] = record
				}
				let isNewer =
					(number != nil && suite == nil)
					|| value.signatureFields.keys.contains { $0 > 1 }
				if record == nil, isNewer { omitsNewerRecords = true }
			}
			return records
		}
		let currentKeys = try await read(
			RecordPath.currentKey, decode: CurrentKeyRecord.init(dataModel:))
		let keyPackages = try await read(
			RecordPath.keyPackage, decode: KeyPackageRecord.init(dataModel:))

		let declaration = try await session.records(in: RecordPath.declaration.collection)
			.first { $0.key == RecordPath.declaration.recordKey }
		if declaration != nil { occupiedPaths.insert(.declaration) }

		self.occupiedPaths = occupiedPaths
		records = PublishedRecords(
			currentKeys: currentKeys, keyPackages: keyPackages,
			// No bytes are a declaration with no valid key, and `nil` would be no declaration.
			declaredKey: declaration.map {
				$0.value["currentKey"]?.bytesValue ?? Data()
			},
			omitsNewerRecords: omitsNewerRecords)
	}

	/// The call that writes `plan` to the repository of `did`, unless it has changed.
	func input(writing plan: RecordWritePlan, to did: Atproto.DID) throws -> ApplyWrites.Input {
		func write(_ value: LexiconJSON, to path: RecordPath) -> ApplyWrites.Write {
			.init(
				action: occupiedPaths.contains(path) ? .update : .create,
				collection: path.collection, rkey: path.recordKey, value: value)
		}
		var writes: [ApplyWrites.Write] = []
		if let declaration = plan.declaration {
			let value = try JSONDecoder.atproto.decode(
				LexiconJSON.self, from: declaration.recordJSON)
			writes.append(write(value, to: .declaration))
		}
		if let currentKey = plan.currentKey {
			guard currentKey.did == DID(did.rawValue) else {
				throw RepositoryError.didMismatch
			}
			writes.append(
				write(.init(currentKey.dataModel), to: .currentKey(plan.suite)))
		}
		writes.append(write(.init(plan.keyPackage.dataModel), to: .keyPackage(plan.suite)))
		return .init(schema: .init(repo: did, writes: writes, swapCommit: commit))
	}
}
