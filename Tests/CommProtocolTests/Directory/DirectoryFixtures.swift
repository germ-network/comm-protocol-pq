import Foundation
import Testing

@testable import CommProtocol

extension Identity {
	/// Returns this identity's key record as read from its repository.
	///
	/// - Parameter revision: The last digit of the commit's TID, from 2 to 7.
	func keyRecord(
		through hops: [SuccessionHop] = [], counter: UInt64 = 1, at revision: Int
	) throws -> VerifiedRecord<CurrentKeyRecord> {
		VerifiedRecord(
			try CurrentKeyRecord(
				descriptor: descriptor, hops: hops, counter: counter, signedBy: key),
			in: descriptor.claim.did, at: .currentKey(.suite1),
			cid: "key record \(counter)", revision: "3l2222222222\(revision)")
	}
}

extension KeyRecordReading {
	var acceptedPin: Pin? {
		if case .accepted(let pin) = self { pin } else { nil }
	}
}
