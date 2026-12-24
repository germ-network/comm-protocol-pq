import CommProtocolAttachments
import Crypto
import Foundation
import RAAE
import SEAL
import Testing

@testable import CommProtocol

struct AttachmentSealingTests {
	@Test(
		"A sealed plaintext opens, whole and segment by segment",
		arguments: [0, 1, 65_360, 65_361, 200_000])
	func roundTrips(length: Int) throws {
		Issue.record("unimplemented")
	}

	@Test("The attachment describes the blob and the plaintext")
	func attachmentDescribesBlob() throws {
		Issue.record("unimplemented")
	}

	@Test("Each sealing has a key and a salt of its own")
	func sealsAfresh() throws {
		Issue.record("unimplemented")
	}

	@Test("An attachment that went through a message opens the same blob again")
	func opensAfterMessage() throws {
		Issue.record("unimplemented")
	}

	@Test("One segment opens from the header and its own bytes")
	func opensOneSegment() throws {
		Issue.record("unimplemented")
	}

	@Test("Slices of data are sealed and opened like copies")
	func takesSlices() throws {
		Issue.record("unimplemented")
	}

	@Test("A blob with any other bytes or length is not the one named")
	func refusesAlteredBlob() throws {
		Issue.record("unimplemented")
	}

	@Test("A blob with a padded slot opens, and one with altered padding is not the one named")
	func checksPadding() throws {
		Issue.record("unimplemented")
	}

	@Test("An altered or moved segment doesn't open")
	func refusesAlteredSegment() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"Another object sealed under the same key is refused, with its header or with the right one"
	)
	func refusesSubstituteFromKeyHolder() throws {
		Issue.record("unimplemented")
	}

	@Test("A blob that matches its digest but not `sealHeader` is refused")
	func checksAgainstSealHeader() throws {
		Issue.record("unimplemented")
	}

	@Test(
		"A wrong commitment, key, plaintext digest or header size is refused before any segment opens"
	)
	func refusesWrongCommitment() throws {
		Issue.record("unimplemented")
	}

	@Test("A plaintext digest that the sender sealed but the plaintext doesn't have is refused")
	func refusesFalsePlaintextDigest() throws {
		Issue.record("unimplemented")
	}

	@Test("A claimed length over the limit is refused, and one at the limit is not")
	func limitsPlaintextLength() throws {
		Issue.record("unimplemented")
	}

	@Test("Segments opened in order lead to the checkpoints and the plaintext digest")
	func digestsWhileOpening() throws {
		Issue.record("unimplemented")
	}
}
