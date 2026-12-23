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
		fatalError("unimplemented")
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
		fatalError("unimplemented")
	}

	/// The call that writes `plan` to the repository of `did`, unless it has changed.
	func input(writing plan: RecordWritePlan, to did: Atproto.DID) throws -> ApplyWrites.Input {
		fatalError("unimplemented")
	}
}
