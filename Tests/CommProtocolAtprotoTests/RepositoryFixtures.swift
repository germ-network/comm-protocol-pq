import AtprotoTypes
import AtprotoTypesVerify
import AtprotoTypesVerifyMocks
import Crypto
import Foundation

/// A repository that holds `records` by path, as a CAR file with every block.
///
/// The tree is one node, which the verifier accepts though no PDS would build it.
func repositoryCAR(
	of did: Atproto.DID, records: [String: DAGCBORValue], rev: String = "3lbwqrstuvwxy",
	signedBy key: P256.Signing.PrivateKey
) throws -> Data {
	let blocks = try records.sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }
		.map { (path: $0.key, block: try RepoFixture.block($0.value)) }
	let tree = try RepoFixture.block(
		RepoFixture.node(entries: blocks.map { (key: $0.path, value: $0.block.cid) }))
	let commit = try RepoFixture.block(
		RepoFixture.commit(did: did, dataRoot: tree.cid, rev: rev, signedBy: key))
	return RepoFixture.car(root: commit.cid, blocks: [commit, tree] + blocks.map(\.block))
}
