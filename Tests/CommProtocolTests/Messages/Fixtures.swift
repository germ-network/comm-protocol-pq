import Foundation

@testable import CommProtocol

let day: TimeInterval = 86_400

/// A 00:00 UTC.
let midnight = Date(timeIntervalSince1970: 20_000 * day)

let aliceDID = DID("did:plc:alice")!
let bobDID = DID("did:plc:bob")!

extension MailboxKey {
	/// A key told apart from others by `number`.
	init(number: UInt8) {
		self.init(Data(repeating: number, count: 32))!
	}
}

/// Grants for the keys numbered `numbers`, as minted at `date`.
func grants(
	_ numbers: ClosedRange<UInt8>, host: String = "a", mintedAt date: Date = midnight
) -> [Grant] {
	numbers.map {
		Grant(key: MailboxKey(number: $0), host: host, expiry: Grant.expiry(mintedAt: date))
	}
}

/// A lineage told apart from others by `number`.
func lineage(_ number: UInt8) -> LineageID {
	let digest = Data(repeating: number, count: 32)
	return LineageID(genesis: IdentityDescriptorRef(Data([0, 1]) + digest)!)
}

extension SenderContext {
	/// The member at index `number`, in the lineage of the same number unless another is given.
	init(number: UInt8, lineage: LineageID? = nil, formationDepth: UInt64 = 0) {
		self.init(
			member: UInt64(number),
			lineage: lineage ?? CommProtocolTests.lineage(number),
			formationDepth: formationDepth)
	}
}

/// SplitMix64, so that a random test does the same on every run.
struct SeededGenerator: RandomNumberGenerator {
	private var state: UInt64

	init(seed: UInt64) {
		state = seed
	}

	mutating func next() -> UInt64 {
		state &+= 0x9e37_79b9_7f4a_7c15
		var mixed = state
		mixed = (mixed ^ (mixed >> 30)) &* 0xbf58_476d_1ce4_e5b9
		mixed = (mixed ^ (mixed >> 27)) &* 0x94d0_49bb_1331_11eb
		return mixed ^ (mixed >> 31)
	}
}
