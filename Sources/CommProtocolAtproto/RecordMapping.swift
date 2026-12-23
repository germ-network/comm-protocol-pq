import AtprotoTypesVerify
import CommProtocol
import Foundation

// Each `init(dataModel:)` returns `nil` if a field is missing or is of another type, and ignores
// fields it doesn't know.

extension CurrentKeyRecord {
	init?(dataModel value: DAGCBORValue) {
		guard let identityDescriptor = value["identityDescriptor"]?.bytesValue,
			let succession = value["succession"]?.elements(Hop.init(dataModel:)),
			let did = value["did"]?.stringValue.flatMap(DID.init),
			let counter = value["counter"]?.integerValue.flatMap(UInt64.init(exactly:)),
			let signatures = value.signatures
		else { return nil }
		self.init(
			identityDescriptor: identityDescriptor, succession: succession, did: did,
			counter: counter, signatures: signatures)
	}

	/// The record to write, with its `$type`. Its counter is at most 2^53 − 1, as in every plan.
	var dataModel: DAGCBORValue {
		.map(
			[
				("$type", .string(RecordPath.currentKey(.suite1).collection)),
				("identityDescriptor", .bytes(identityDescriptor)),
				(
					"succession",
					.array(
						succession.map {
							.map([
								("from", .bytes($0.from)),
								("proof", .bytes($0.proof)),
							])
						})
				),
				("did", .string(did.description)),
				("counter", .integer(Int64(counter))),
			] + signatures.map { ("sigV\($0.key)", .bytes($0.value)) })
	}
}

extension CurrentKeyRecord.Hop {
	fileprivate init?(dataModel value: DAGCBORValue) {
		guard let from = value["from"]?.bytesValue, let proof = value["proof"]?.bytesValue
		else { return nil }
		self.init(from: from, proof: proof)
	}
}

extension KeyPackageRecord {
	init?(dataModel value: DAGCBORValue) {
		guard let keyPackage = value["keyPackage"]?.bytesValue,
			let objects = value["objects"]?.elements(\.bytesValue),
			let relay = value["relay"]?.stringValue,
			let counter = value["counter"]?.integerValue.flatMap(UInt64.init(exactly:)),
			let signatures = value.signatures
		else { return nil }
		self.init(
			keyPackage: keyPackage, objects: objects, relay: relay, counter: counter,
			signatures: signatures)
	}

	/// The record to write, with its `$type`. Its counter is at most 2^53 − 1, as in every plan.
	var dataModel: DAGCBORValue {
		.map(
			[
				("$type", .string(RecordPath.keyPackage(.suite1).collection)),
				("keyPackage", .bytes(keyPackage)),
				("objects", .array(objects.map(DAGCBORValue.bytes))),
				("relay", .string(relay)),
				("counter", .integer(Int64(counter))),
			] + signatures.map { ("sigV\($0.key)", .bytes($0.value)) })
	}
}

extension BlueskyPolicyRecord {
	init?(dataModel value: DAGCBORValue) {
		guard let policy = value["policy"]?.stringValue else { return nil }
		self.init(policy: policy)
	}
}

extension AuthorityRecord {
	init?(dataModel value: DAGCBORValue) {
		guard let did = value["did"]?.stringValue.flatMap(DID.init),
			let proofs = value["proofs"]?.elements(\.bytesValue)
		else { return nil }
		self.init(did: did, proofs: proofs)
	}
}

extension DAGCBORValue {
	/// The value of every field `sigVn`, by `n`: a decimal number from 1 to 65535 with no
	/// leading zeros.
	var signatureFields: [UInt16: DAGCBORValue] {
		guard case .map(let entries) = self else { return [:] }
		return entries.reduce(into: [:]) { fields, entry in
			guard entry.key.hasPrefix("sigV"),
				let version = UInt16(entry.key.dropFirst(4)),
				version > 0, entry.key == "sigV\(version)"
			else { return }
			fields[version] = entry.value
		}
	}

	/// The bytes of every field `sigVn`, by `n`, or `nil` if one isn't bytes: the signatures cover
	/// which of these fields there are.
	fileprivate var signatures: [UInt16: Data]? {
		let fields = signatureFields
		let signatures = fields.compactMapValues(\.bytesValue)
		return signatures.count == fields.count ? signatures : nil
	}

	/// The elements of this array, or `nil` if it isn't one or `transform` gives `nil` for any.
	fileprivate func elements<Element>(
		_ transform: (DAGCBORValue) -> Element?
	) -> [Element]? {
		guard let values = arrayValue else { return nil }
		let elements = values.compactMap(transform)
		return elements.count == values.count ? elements : nil
	}
}
