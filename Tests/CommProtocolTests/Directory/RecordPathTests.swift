import Foundation
import Testing

@testable import CommProtocol

struct RecordPathTests {
	@Test(
		"A record is in the collection and under the key that holds it",
		arguments: [
			(
				RecordPath.currentKey(.suite1),
				"lexicon.placeholder.messaging.currentKey", "1"
			),
			(.keyPackage(.suite1), "lexicon.placeholder.messaging.keyPackage", "1"),
			(.blueskyPolicy, "lexicon.placeholder.messaging.bsky", "self"),
			(
				.authority(for: aliceDID),
				"lexicon.placeholder.messaging.authority",
				"did:plc:alice"
			),
			(.declaration, "com.germnetwork.declaration", "self"),
		])
	func namesRecord(path: RecordPath, collection: String, recordKey: String) {
		#expect(path.collection == collection)
		#expect(path.recordKey == recordKey)
	}
}
