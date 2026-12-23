import AtprotoTypesVerify
import CommProtocol
import Foundation

// Each `init(dataModel:)` returns `nil` if a field is missing or is of another type, and ignores fields
// it doesn't know.

extension CurrentKeyRecord {
	init?(dataModel value: DAGCBORValue) {
		fatalError("unimplemented")
	}

	/// The record to write, with its `$type`.
	var dataModel: DAGCBORValue {
		fatalError("unimplemented")
	}
}

extension KeyPackageRecord {
	init?(dataModel value: DAGCBORValue) {
		fatalError("unimplemented")
	}

	/// The record to write, with its `$type`.
	var dataModel: DAGCBORValue {
		fatalError("unimplemented")
	}
}

extension BlueskyPolicyRecord {
	init?(dataModel value: DAGCBORValue) {
		fatalError("unimplemented")
	}
}

extension AuthorityRecord {
	init?(dataModel value: DAGCBORValue) {
		fatalError("unimplemented")
	}
}

extension DAGCBORValue {
	/// The value of every field `sigVn`, by `n`: a decimal number from 1 to 65535 with no
	/// leading zeros.
	var signatureFields: [UInt16: DAGCBORValue] {
		fatalError("unimplemented")
	}
}
