import Crypto
import Foundation
import SequenceHashing

/// A domain-separation label for a SequenceHash (spec section 13.4).
///
/// `comm-protocol/suite0-sign/1` is missing because it is "a raw prefix to the Ed25519
/// message, not a SequenceHash label".
enum Label: String, CaseIterable {
	case identityDescriptor = "comm-protocol/identity-descriptor/1"
	case succession = "comm-protocol/succession/1"
	case successionProof = "comm-protocol/succession-proof/1"
	case versions = "comm-protocol/versions/1"
	case keyRecord = "comm-protocol/key-record/1"
	case successionChain = "comm-protocol/succession-chain/1"
	case keyPackageRecord = "comm-protocol/key-package-record/1"
	case leafCredential = "comm-protocol/leaf-credential/1"
	case contentReference = "comm-protocol/content-ref/1"
}

/// One input to a labelled hash, in the byte form spec section 4.1 gives its type.
///
/// An enumerated value enters "as two inputs, its tag and then its value".
enum HashInput {
	/// Bytes as they are: a reference to an object, a key, or an encoded object.
	case bytes(Data)
	/// A variable-length list, which enters as the hash of its elements under its own
	/// label, by the hash function of the hash that contains it.
	case list(Label, [HashInput])

	/// The input for a value that is absent.
	static let absent = HashInput.bytes(Data())

	static func uint16(_ value: UInt16) -> HashInput {
		.bytes(withUnsafeBytes(of: value.bigEndian) { Data($0) })
	}

	static func uint64(_ value: UInt64) -> HashInput {
		.bytes(withUnsafeBytes(of: value.bigEndian) { Data($0) })
	}

	static func utf8(_ string: String) -> HashInput {
		.bytes(Data(string.utf8))
	}
}

extension ProtocolSuite {
	/// Returns `Hash_s(label; inputs)` of spec section 4.1, where `s` is this suite.
	func hash(under label: Label, over inputs: [HashInput]) -> Data {
		let items = inputs.map { input in
			switch input {
			case .bytes(let bytes): bytes
			case .list(let label, let elements): hash(under: label, over: elements)
			}
		}
		let customization = Data(label.rawValue.utf8)
		return switch self {
		case .suite0, .suite1:
			Data(SequenceHash<SHA256>.hash(items, customization: customization))
		}
	}
}
