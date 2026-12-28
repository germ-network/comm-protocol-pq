import Foundation
import Testing
import VectorSupport

@testable import CommProtocol

struct IntroductionTests {
	/// Introductions encoded by another implementation.
	struct Vector: Decodable {
		let name: String
		let grants: [CohortEnvelopeTests.Vector.Given]
		let standingGrant: HexData
		let firstFrame: HexData?
		let encoded: HexData
	}

	/// A supply of the grant `grants(1...1)[0]`.
	private let supply: CBORItem = [
		[
			.text("a"),
			[
				[
					.integer(Int(grants(1...1)[0].expiry)),
					[.bytes(Data(repeating: 1, count: 32))],
				]
			],
		]
	]
	private let standingGrant = CBORItem.bytes(Data(repeating: 9, count: 32))

	private func decode(_ item: CBORItem) throws -> Introduction {
		try StrictCBOR.decode(Introduction.self, from: item.encoding)
	}

	@Test(
		"Known encodings decode to the fields they were made from, and encode to the same bytes"
	)
	func codesKnownIntroductions() throws {
		for vector in try VectorFile.load("introduction", as: [Vector].self) {
			let standingGrant = try #require(MailboxKey(vector.standingGrant.bytes))
			let introduction = try #require(
				Introduction(
					grants: CohortEnvelopeTests.supplies(vector.grants),
					standingGrant: standingGrant,
					firstFrame: vector.firstFrame?.bytes))
			let name = Comment(rawValue: vector.name)
			#expect(try StrictCBOR.encode(introduction) == vector.encoded.bytes, name)
			let decoded = try StrictCBOR.decode(
				Introduction.self, from: vector.encoded.bytes)
			#expect(decoded == introduction, name)
		}
	}

	@Test("Unknown keys are ignored")
	func ignoresUnknownKeys() throws {
		let known = try decode(.map([(2, .map([(0, supply)])), (3, standingGrant)]))
		#expect(known.grants == [0: Supply(grants(1...1))])
		#expect(known.standingGrant == MailboxKey(number: 9))
		// 1 is reserved.
		#expect(
			try decode(
				.map([
					(1, [0]), (2, .map([(0, supply)])), (3, standingGrant),
					(5, .null), (-1, .text("x")),
				])) == known)
	}

	@Test(
		"An introduction without grants or a standing grant, or with an empty map of grants, does not parse"
	)
	func rejectsBrokenIntroductions() throws {
		let grants = CBORItem.map([(0, supply)])
		#expect(throws: Never.self) {
			try decode(.map([(2, grants), (3, standingGrant)]))
		}

		let broken: KeyValuePairs<String, CBORItem> = [
			"no grants": .map([(3, standingGrant)]),
			"no standing grant": .map([(2, grants)]),
			"empty grants": .map([(2, .map([])), (3, standingGrant)]),
			"null for grants": .map([(2, .null), (3, standingGrant)]),
			"null for a standing grant": .map([(2, grants), (3, .null)]),
			"an empty supply": .map([(2, .map([(0, [])])), (3, standingGrant)]),
			"a supply as text": .map([(2, .map([(0, .text("a"))])), (3, standingGrant)]
			),
			"a negative member index": .map([
				(2, .map([(-1, supply)])), (3, standingGrant),
			]),
			"grants as an array": .map([(2, [0, supply]), (3, standingGrant)]),
			"a standing grant of 31 bytes": .map([
				(2, grants), (3, .bytes(Data(count: 31))),
			]),
			"a standing grant as text": .map([
				(2, grants), (3, .text(String(repeating: "a", count: 32))),
			]),
			"unsorted keys": .map([(3, standingGrant), (2, grants)]),
			"an array": [grants, standingGrant],
			"trailing bytes": .encoded(
				CBORItem.map([(2, grants), (3, standingGrant)]).encoding + [0]),
		]
		for (fault, item) in broken {
			#expect(throws: DecodingError.self, "\(fault)") { try decode(item) }
		}
	}

	@Test(
		"A first frame is kept byte for byte even if it is no envelope, and must be a byte string"
	)
	func keepsFirstFrame() throws {
		let fields: KeyValuePairs = [2: CBORItem.map([(0, supply)]), 3: standingGrant]
		func encoding(of firstFrame: CBORItem) -> CBORItem {
			.map(fields.map { ($0.key, $0.value) } + [(4, firstFrame)])
		}
		let envelope = try StrictCBOR.encode(CohortEnvelope(seq: 1, content: Data()))
		for bytes in [envelope, Data("garbage".utf8), Data()] {
			let item = encoding(of: .bytes(bytes))
			let introduction = try decode(item)
			#expect(introduction.firstFrame == bytes)
			#expect(introduction.grants == [0: Supply(grants(1...1))])
			#expect(try StrictCBOR.encode(introduction) == Data(item.encoding))
		}

		let broken: [CBORItem] = [.null, .text("a"), .integer(1), [1], .encoded(envelope)]
		for item in broken {
			#expect(throws: DecodingError.self) { try decode(encoding(of: item)) }
		}
	}

	@Test("A supply that cannot be read leaves the rest of the introduction readable")
	func keepsReadableSupplies() throws {
		let unreadable: CBORItem = [[7, [[1, [standingGrant]]]]]
		let introduction = try decode(
			.map([(2, .map([(0, unreadable), (1, supply)])), (3, standingGrant)]))
		#expect(introduction.grants == [0: Supply([]), 1: Supply(grants(1...1))])
		#expect(introduction.standingGrant == MailboxKey(number: 9))
		#expect(throws: EncodingError.self) { try StrictCBOR.encode(introduction) }
	}

	@Test("An introduction is not created without grants for each member it names")
	func needsGrants() throws {
		let key = MailboxKey(number: 9)
		let supply = Supply(grants(1...1))
		#expect(Introduction(grants: [0: supply], standingGrant: key) != nil)
		let incomplete: [[UInt64: Supply]] = [
			[:], [0: Supply([])], [0: supply, 1: Supply([])],
		]
		for grants in incomplete {
			#expect(Introduction(grants: grants, standingGrant: key) == nil)
		}
	}
}
