import Foundation
import Testing

@testable import CommProtocol

/// One side of a session: an identity with a KeyPackage it published.
struct Member {
	let identity: Identity
	let keyPackage: KeyPackageContents
	let record: VerifiedRecord<KeyPackageRecord>

	/// Creates a member whose KeyPackage is `keyPackage`, or a good one named `name`.
	init(
		_ identity: Identity, _ name: String, keyPackage: KeyPackageContents? = nil,
		counter: UInt64 = 1
	) throws {
		self.identity = identity
		self.keyPackage = try keyPackage ?? identity.keyPackage(name)
		record = try identity.keyPackageRecord(
			of: self.keyPackage, relay: "\(name).example.com", counter: counter,
			in: identity.descriptor.claim.did)
	}

	/// The KeyPackage as others read it.
	var published: CurrentKeyPackage {
		CurrentKeyPackage(
			descriptor: identity.descriptor, reference: keyPackage.reference,
			record: record.record)
	}
}

extension InMemoryScheme {
	/// The scheme of the owner of `own`'s KeyPackage, which can read those of `others`.
	init(of own: Member, reading others: Member...) {
		self.init(
			keyPackages: SampleKeyPackages([own.keyPackage] + others.map(\.keyPackage)),
			held: [own.keyPackage.reference])
	}
}

/// What a founder tells a recipient with index 1.
let sampleIntroduction = Introduction(
	grants: [1: Supply(grants(1...2))], standingGrant: MailboxKey(number: 9))!

/// Returns `value` as it is after it was stored as JSON, and as CBOR.
func stored<Value: Codable>(_ value: Value) throws -> [Value] {
	[
		try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value)),
		try StrictCBOR.decode(Value.self, from: StrictCBOR.encode(value)),
	]
}
