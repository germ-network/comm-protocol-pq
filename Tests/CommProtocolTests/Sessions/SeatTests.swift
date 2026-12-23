import Foundation
import SwiftCbor
import Testing

@testable import CommProtocol

private let suite1Type: UInt16 = 0xF001
/// Not the identity keys' algorithm, so that a check can't confuse the two.
private let leafKeyScheme: UInt16 = 0x0904
private let thisSession = CredentialContext.oneToOne(groupID: Data("group".utf8))

extension SeatView {
	/// A leaf in the group `group`.
	init(
		_ credential: Data, key: String, keyScheme: UInt16 = leafKeyScheme,
		type: UInt16 = suite1Type, required: Set<UInt16> = [suite1Type]
	) {
		self.init(
			groupID: Data("group".utf8), requiredCredentialTypes: required,
			credentialType: type, credential: credential, key: Data(key.utf8),
			keyScheme: keyScheme)
	}
}

extension Identity {
	/// Returns the encoded credential that this identity signs for `leafKey`.
	func credential(
		for leafKey: String, in context: CredentialContext = .prejoin,
		scheme: UInt16 = leafKeyScheme
	) throws -> Data {
		try StrictCBOR.encode(
			#require(
				try LeafCredential(
					leafKey: Data(leafKey.utf8), leafKeyScheme: scheme,
					context: context, descriptor: descriptor, identityKey: key))
		)
	}

	/// Returns the seat of a leaf that enters with the key `key 1`.
	func seat() throws -> Seat {
		try #require(
			Seat.checkEntry(
				of: SeatView(credential(for: "key 1"), key: "key 1"), beside: nil,
				resolving: descriptors(of: [self])
			).seat)
	}
}

extension SeatVerdict {
	/// The seat of a valid leaf.
	var seat: Seat? {
		if case .valid(let seat) = self { seat } else { nil }
	}
}

/// Returns a reader that has the descriptors of `identities` only.
private func descriptors(
	of identities: [Identity]
) -> (IdentityDescriptorRef) -> IdentityDescriptor? {
	{ reference in
		identities.map(\.descriptor).first { $0.reference == reference }
	}
}

/// Fails the test if a check asks for a descriptor.
private func expectNoRequest(_ reference: IdentityDescriptorRef) -> IdentityDescriptor? {
	Issue.record("asked for \(reference)")
	return nil
}

/// Validity of the leaves of a 1:1 session.
struct SeatTests {
	private let alice: Identity
	private let bob: Identity
	/// Succeeds `alice`.
	private let newAlice: Identity

	init() throws {
		alice = try Identity(seed: Data(repeating: 1, count: 32))
		bob = try Identity(seed: Data(repeating: 2, count: 32), claim: .atproto(bobDID))
		newAlice = try alice.successor(seed: 3)
	}

	/// Returns a credential with any content, so also one that `LeafCredential` can't have.
	private func handmadeCredential(
		naming descriptor: IdentityDescriptor, signedBy key: IdentitySigningKey,
		for leafKey: String, context: TaggedBytes = CredentialContext.prejoin.encoded,
		extraFields: [Int: CBORItem] = [:]
	) throws -> Data {
		let signature = try key.signature(
			under: .leafCredential,
			over: [
				.bytes(descriptor.reference.bytes), .uint16(context.tag),
				.bytes(context.bytes), .uint16(leafKeyScheme),
				.bytes(Data(leafKey.utf8)),
			])
		let fields: [Int: CBORItem] = [
			1: .bytes(descriptor.reference.bytes),
			2: [.integer(Int(context.tag)), .bytes(context.bytes)],
			3: .integer(Int(leafKeyScheme)), 4: .bytes(signature),
		]
		return CBORItem.sortedMap(fields.merging(extraFields) { $1 }).encoding
	}

	/// Returns the verdict on a founding leaf of `alice` or `bob`.
	private func entry(_ view: SeatView, beside other: Seat? = nil) -> SeatVerdict {
		Seat.checkEntry(of: view, beside: other, resolving: descriptors(of: [alice, bob]))
	}

	/// Returns the verdict on a commit by the member of `seat`, who may present the credential of
	/// any of `successors`.
	private func commit(
		_ seat: Seat, to view: SeatView, successors: Identity...
	) -> SeatVerdict {
		seat.checkCommit(to: view, resolving: descriptors(of: successors))
	}

	// MARK: Entering

	@Test(
		"Both leaves of a new session are valid with the prejoin credentials of their KeyPackages"
	)
	func acceptsFoundingLeaves() throws {
		let aliceCredential = try alice.credential(for: "a")
		let bobCredential = try bob.credential(for: "b")
		let aliceView = SeatView(aliceCredential, key: "a")
		let bobView = SeatView(bobCredential, key: "b")

		let aliceSeat = try #require(entry(aliceView).seat)
		let bobSeat = try #require(entry(bobView, beside: aliceSeat).seat)
		#expect(entry(aliceView, beside: bobSeat) == .valid(aliceSeat))

		#expect(try StrictCBOR.encode(aliceSeat.credential) == aliceCredential)
		#expect(aliceSeat.descriptor == alice.descriptor)
		#expect(try StrictCBOR.encode(bobSeat.credential) == bobCredential)
		#expect(bobSeat.descriptor == bob.descriptor)
	}

	@Test(
		"A leaf's credential type is one the group requires, and that of its descriptor's suite"
	)
	func bindsCredentialType() throws {
		let credential = try alice.credential(for: "key 1")
		func verdict(type: UInt16, required: Set<UInt16>) -> SeatVerdict {
			entry(SeatView(credential, key: "key 1", type: type, required: required))
		}
		#expect(verdict(type: 0xF001, required: [0xF001]).seat != nil)
		#expect(verdict(type: 0xF001, required: [0xF001, 0xF002]).seat != nil)

		#expect(verdict(type: 0xF001, required: [0xF002]) == .invalid)
		#expect(verdict(type: 0xF001, required: []) == .invalid)
		#expect(verdict(type: 0xF002, required: [0xF001, 0xF002]) == .invalid)
	}

	@Test("A leaf whose credential does not decode is invalid")
	func rejectsMalformedCredentials() throws {
		func verdict(_ credential: Data) -> SeatVerdict {
			entry(SeatView(credential, key: "key 1"))
		}
		func handmade(
			context: TaggedBytes = CredentialContext.prejoin.encoded,
			extraFields: [Int: CBORItem] = [:]
		) throws -> Data {
			try handmadeCredential(
				naming: alice.descriptor, signedBy: alice.key, for: "key 1",
				context: context, extraFields: extraFields)
		}
		let good = try handmade()
		#expect(verdict(good).seat != nil)

		#expect(verdict(Data()) == .invalid)
		#expect(verdict(good.dropLast()) == .invalid)
		#expect(verdict(good + [0]) == .invalid)
		#expect(try verdict(handmade(extraFields: [5: 0])) == .invalid)
		#expect(
			try verdict(handmade(context: TaggedBytes(tag: 3, bytes: Data([0]))))
				== .invalid)
		#expect(
			try verdict(handmade(context: TaggedBytes(tag: 4, bytes: Data())))
				== .invalid)
	}

	@Test("A leaf enters only with the key and algorithm that its identity key signed")
	func bindsLeafKeyToCredential() throws {
		let credential = try alice.credential(for: "key 1")
		#expect(entry(SeatView(credential, key: "key 1")).seat != nil)
		#expect(entry(SeatView(credential, key: "key 2")) == .invalid)
		#expect(entry(SeatView(credential, key: "key 1", keyScheme: 0x0905)) == .invalid)

		let otherScheme = try alice.credential(for: "key 1", scheme: 0x0905)
		#expect(entry(SeatView(otherScheme, key: "key 1", keyScheme: 0x0905)).seat != nil)
		#expect(entry(SeatView(otherScheme, key: "key 1")) == .invalid)
	}

	@Test(
		"A credential that names a descriptor but is signed by another identity key is invalid, at entry and in a commit"
	)
	func rejectsForgedCredentials() throws {
		func entryVerdict(signedBy key: IdentitySigningKey) throws -> SeatVerdict {
			let credential = try handmadeCredential(
				naming: alice.descriptor, signedBy: key, for: "key 1")
			return entry(SeatView(credential, key: "key 1"))
		}
		#expect(try entryVerdict(signedBy: alice.key).seat != nil)
		#expect(try entryVerdict(signedBy: bob.key) == .invalid)

		let seat = try alice.seat()
		func commitVerdict(signedBy key: IdentitySigningKey) throws -> SeatVerdict {
			let credential = try handmadeCredential(
				naming: newAlice.descriptor, signedBy: key, for: "key 2",
				context: thisSession.encoded)
			return commit(
				seat, to: SeatView(credential, key: "key 2"), successors: newAlice)
		}
		#expect(try commitVerdict(signedBy: newAlice.key).seat != nil)
		#expect(try commitVerdict(signedBy: alice.key) == .invalid)
		#expect(try commitVerdict(signedBy: bob.key) == .invalid)
	}

	@Test(
		"A leaf enters in the prejoin context or this session's, not another session's or a bundle's"
	)
	func bindsContextToSession() throws {
		func verdict(_ context: CredentialContext) throws -> SeatVerdict {
			entry(
				SeatView(
					try alice.credential(for: "key 1", in: context),
					key: "key 1"))
		}
		#expect(try verdict(.prejoin).seat != nil)
		#expect(try verdict(thisSession).seat != nil)
		#expect(try verdict(.oneToOne(groupID: Data("other".utf8))) == .invalid)
		#expect(try verdict(.oneToOne(groupID: Data())) == .invalid)
		#expect(try verdict(.bundle(id: Data("group".utf8))) == .invalid)
	}

	@Test("Two leaves with one DID are invalid, also with different descriptors")
	func rejectsSecondLeafOfOneDID() throws {
		let otherLineage = try Identity(seed: Data(repeating: 4, count: 32))
		let aliceSeat = try alice.seat()
		let bobSeat = try bob.seat()
		for second in [alice, newAlice, otherLineage] {
			let view = SeatView(try second.credential(for: "key 2"), key: "key 2")
			func verdict(beside other: Seat?) -> SeatVerdict {
				Seat.checkEntry(
					of: view, beside: other,
					resolving: descriptors(of: [second]))
			}
			#expect(verdict(beside: nil).seat != nil)
			#expect(verdict(beside: bobSeat).seat != nil)
			#expect(verdict(beside: aliceSeat) == .invalid)
		}
	}

	// MARK: Keeping the credential

	@Test("A first commit that keeps the leaf key is invalid, and a later one is valid")
	func firstCommitChangesLeafKey() throws {
		let credential = try alice.credential(for: "key 1")
		let entered = try #require(entry(SeatView(credential, key: "key 1")).seat)
		#expect(commit(entered, to: SeatView(credential, key: "key 1")) == .invalid)

		let moved = try #require(
			commit(entered, to: SeatView(credential, key: "key 2")).seat)
		#expect(moved != entered)
		#expect(commit(moved, to: SeatView(credential, key: "key 2")) == .valid(moved))
	}

	@Test(
		"A leaf moves from key to key under its first credential, but never back to one it held"
	)
	func neverReturnsToEarlierKey() throws {
		let credential = try alice.credential(for: "key 1")
		var seat = try #require(entry(SeatView(credential, key: "key 1")).seat)
		for number in 2...4 {
			seat = try #require(
				commit(seat, to: SeatView(credential, key: "key \(number)")).seat)
			#expect(try StrictCBOR.encode(seat.credential) == credential)
			#expect(seat.descriptor == alice.descriptor)
			for earlier in 1..<number {
				#expect(
					commit(
						seat,
						to: SeatView(credential, key: "key \(earlier)"))
						== .invalid)
			}
		}
	}

	@Test("A leaf that keeps its key keeps its credential, byte for byte")
	func keptKeyKeepsCredential() throws {
		let credential = try alice.credential(for: "key 1")
		let entered = try #require(entry(SeatView(credential, key: "key 1")).seat)
		let seat = try #require(
			commit(entered, to: SeatView(credential, key: "key 2")).seat)
		#expect(commit(seat, to: SeatView(credential, key: "key 2")) == .valid(seat))

		// The same statement with another signature, since ML-DSA signs with randomness.
		let signedAgain = try alice.credential(for: "key 1")
		try #require(signedAgain != credential)
		#expect(entry(SeatView(signedAgain, key: "key 1")).seat != nil)
		for other in [
			signedAgain, try alice.credential(for: "key 2"),
			try alice.credential(for: "key 2", in: thisSession),
		] {
			let view = SeatView(other, key: "key 2")
			#expect(commit(seat, to: view, successors: alice) == .invalid)
		}
	}

	@Test("A commit with a kept credential is still checked for its type and encoding")
	func checksKeptCredential() throws {
		let good = try handmadeCredential(
			naming: alice.descriptor, signedBy: alice.key, for: "key 1")
		let entered = try #require(entry(SeatView(good, key: "key 1")).seat)
		let seat = try #require(commit(entered, to: SeatView(good, key: "key 2")).seat)
		// Decodes to the same values, but for the unknown field.
		let extended = Data([good[0] + 1]) + good.dropFirst() + [5, 0]
		#expect(
			try StrictCBOR.decode(LeafCredential.self, from: extended)
				== seat.credential)

		for key in ["key 2", "key 3"] {
			#expect(commit(seat, to: SeatView(good, key: key)).seat != nil)
			for view in [
				SeatView(good, key: key, required: [0xF002]),
				SeatView(good, key: key, type: 0xF002, required: [0xF001, 0xF002]),
				SeatView(good, key: key, keyScheme: 0x0905),
				SeatView(extended, key: key),
			] {
				#expect(commit(seat, to: view) == .invalid)
			}
		}
	}

	// MARK: Replacing the credential

	@Test(
		"A successor's credential for this session and a fresh leaf key replaces the first, in a first commit or a later one"
	)
	func acceptsNewIdentityKey() throws {
		let first = try alice.credential(for: "key 1")
		let entered = try #require(entry(SeatView(first, key: "key 1")).seat)
		let moved = try #require(commit(entered, to: SeatView(first, key: "key 2")).seat)
		for seat in [entered, moved] {
			let credential = try newAlice.credential(for: "key 3", in: thisSession)
			let replaced = try #require(
				commit(
					seat, to: SeatView(credential, key: "key 3"),
					successors: newAlice
				).seat)
			#expect(try StrictCBOR.encode(replaced.credential) == credential)
			#expect(replaced.descriptor == newAlice.descriptor)

			let newest = try newAlice.successor(seed: 5)
			let next = try newest.credential(for: "key 4", in: thisSession)
			let again = commit(
				replaced, to: SeatView(next, key: "key 4"), successors: newest)
			#expect(again.seat?.descriptor == newest.descriptor)
		}
	}

	@Test("After a replacement, the leaf's later keys chain from the new credential")
	func chainsFromReplacement() throws {
		let first = try alice.credential(for: "key 1")
		let entered = try #require(entry(SeatView(first, key: "key 1")).seat)
		let second = try newAlice.credential(for: "key 2", in: thisSession)
		let replaced = try #require(
			commit(entered, to: SeatView(second, key: "key 2"), successors: newAlice)
				.seat)

		#expect(commit(replaced, to: SeatView(second, key: "key 2")) == .valid(replaced))
		let moved = try #require(commit(replaced, to: SeatView(second, key: "key 3")).seat)
		#expect(moved.descriptor == newAlice.descriptor)
		#expect(try StrictCBOR.encode(moved.credential) == second)
		for seat in [replaced, moved] {
			#expect(commit(seat, to: SeatView(second, key: "key 4")).seat != nil)
			#expect(commit(seat, to: SeatView(second, key: "key 1")) == .invalid)
		}
	}

	@Test(
		"A new credential signs the leaf's new key, not the one before, and with the session's algorithm"
	)
	func replacementCertifiesNewKey() throws {
		let seat = try alice.seat()
		func verdict(signing leafKey: String, scheme: UInt16 = leafKeyScheme) throws
			-> SeatVerdict
		{
			let credential = try newAlice.credential(
				for: leafKey, in: thisSession, scheme: scheme)
			return commit(
				seat, to: SeatView(credential, key: "key 2"), successors: newAlice)
		}
		#expect(try verdict(signing: "key 2").seat != nil)
		#expect(try verdict(signing: "key 1") == .invalid)
		#expect(try verdict(signing: "key 2", scheme: 0x0905) == .invalid)
	}

	@Test("A new credential for the leaf's current key, or for one it held before, is invalid")
	func replacementNeedsFreshKey() throws {
		let first = try alice.credential(for: "key 1")
		let entered = try #require(entry(SeatView(first, key: "key 1")).seat)
		let moved = try #require(commit(entered, to: SeatView(first, key: "key 2")).seat)
		func verdict(_ seat: Seat, key: String) throws -> SeatVerdict {
			let credential = try newAlice.credential(for: key, in: thisSession)
			return commit(
				seat, to: SeatView(credential, key: key), successors: newAlice)
		}
		#expect(try verdict(entered, key: "key 2").seat != nil)
		#expect(try verdict(entered, key: "key 1") == .invalid)
		#expect(try verdict(moved, key: "key 3").seat != nil)
		#expect(try verdict(moved, key: "key 2") == .invalid)
		#expect(try verdict(moved, key: "key 1") == .invalid)
	}

	@Test("A new credential for the same descriptor is invalid")
	func replacesOnlyForNewDescriptor() throws {
		let seat = try alice.seat()
		func view(_ identity: Identity) throws -> SeatView {
			SeatView(
				try identity.credential(for: "key 2", in: thisSession), key: "key 2"
			)
		}
		#expect(try commit(seat, to: view(newAlice), successors: newAlice).seat != nil)
		#expect(try commit(seat, to: view(alice), successors: alice) == .invalid)
		#expect(
			try seat.checkCommit(to: view(alice), resolving: expectNoRequest)
				== .invalid)
	}

	@Test(
		"A new credential in the prejoin context, or for another session or a bundle, is invalid"
	)
	func replacementIsForThisSession() throws {
		let seat = try alice.seat()
		func verdict(_ context: CredentialContext) throws -> SeatVerdict {
			let credential = try newAlice.credential(for: "key 2", in: context)
			return commit(
				seat, to: SeatView(credential, key: "key 2"), successors: newAlice)
		}
		#expect(try verdict(thisSession).seat != nil)
		#expect(try verdict(.prejoin) == .invalid)
		#expect(try verdict(.oneToOne(groupID: Data("other".utf8))) == .invalid)
		#expect(try verdict(.bundle(id: Data("group".utf8))) == .invalid)
	}

	@Test("A new credential for another DID is invalid")
	func replacementKeepsClaim() throws {
		let seat = try alice.seat()
		func verdict(claiming did: DID) throws -> SeatVerdict {
			let successor = try alice.successor(seed: 3, claim: .atproto(did))
			let credential = try successor.credential(for: "key 2", in: thisSession)
			return commit(
				seat, to: SeatView(credential, key: "key 2"), successors: successor)
		}
		#expect(try verdict(claiming: aliceDID).seat != nil)
		#expect(try verdict(claiming: bobDID) == .invalid)
	}

	@Test("A new credential moves up in the same lineage, by any number of depths")
	func replacementMovesUpLineage() throws {
		let seat = try alice.successor(seed: 3, depth: 5).seat()
		func verdict(_ successor: Identity) throws -> SeatVerdict {
			let credential = try successor.credential(for: "key 2", in: thisSession)
			return commit(
				seat, to: SeatView(credential, key: "key 2"), successors: successor)
		}
		for depth: UInt64 in [6, 7, .max] {
			#expect(try verdict(alice.successor(seed: 4, depth: depth)).seat != nil)
		}
		for depth: UInt64 in [5, 4, 1] {
			#expect(try verdict(alice.successor(seed: 4, depth: depth)) == .invalid)
		}
		#expect(try verdict(alice) == .invalid)
		let otherLineage = try alice.successor(seed: 4, lineage: lineage(1), depth: 6)
		#expect(try verdict(otherLineage) == .invalid)
	}

	// MARK: Resolving

	@Test(
		"A leaf whose descriptor is missing is unresolved, and gets its verdict once it is there"
	)
	func missingDescriptorIsNotInvalid() throws {
		let good = SeatView(try alice.credential(for: "key 1"), key: "key 1")
		let forged = SeatView(try alice.credential(for: "key 1"), key: "key 2")
		for view in [good, forged] {
			#expect(
				Seat.checkEntry(of: view, beside: nil, resolving: { _ in nil })
					== .unresolved(alice.descriptor.reference))
		}
		#expect(entry(good).seat != nil)
		#expect(entry(forged) == .invalid)

		let seat = try alice.seat()
		let credential = try newAlice.credential(for: "key 2", in: thisSession)
		let goodMove = SeatView(credential, key: "key 2")
		let forgedMove = SeatView(credential, key: "key 3")
		for view in [goodMove, forgedMove] {
			#expect(
				commit(seat, to: view) == .unresolved(newAlice.descriptor.reference)
			)
		}
		#expect(commit(seat, to: goodMove, successors: newAlice).seat != nil)
		#expect(commit(seat, to: forgedMove, successors: newAlice) == .invalid)
	}

	@Test("A descriptor other than the one named leaves the leaf unresolved")
	func wrongDescriptorIsNotInvalid() throws {
		let view = SeatView(try alice.credential(for: "key 1"), key: "key 1")
		let sameKey = try Identity(seed: Data(repeating: 1, count: 32), authority: bobDID)
		#expect(entry(view).seat != nil)
		for wrong in [sameKey, bob] {
			#expect(
				Seat.checkEntry(
					of: view, beside: nil, resolving: { _ in wrong.descriptor })
					== .unresolved(alice.descriptor.reference))
		}

		let seat = try alice.seat()
		let move = SeatView(
			try newAlice.credential(for: "key 2", in: thisSession), key: "key 2")
		#expect(commit(seat, to: move, successors: newAlice).seat != nil)
		let sameNewKey = try alice.successor(seed: 3, authority: bobDID)
		for wrong in [sameNewKey, alice, bob] {
			#expect(
				seat.checkCommit(to: move, resolving: { _ in wrong.descriptor })
					== .unresolved(newAlice.descriptor.reference))
		}
	}

	@Test(
		"What is invalid without its descriptor is invalid at once, and a kept credential needs none"
	)
	func asksOnlyForNeededDescriptors() throws {
		let first = try alice.credential(for: "key 1")
		let elsewhere = CredentialContext.oneToOne(groupID: Data("other".utf8))
		for view in [
			SeatView(first, key: "key 1", required: []),
			SeatView(first, key: "key 1", type: 0xF002, required: [0xF002]),
			SeatView(first, key: "key 1", keyScheme: 0x0905),
			SeatView(Data(), key: "key 1"),
			SeatView(try alice.credential(for: "key 1", in: elsewhere), key: "key 1"),
		] {
			#expect(
				Seat.checkEntry(of: view, beside: nil, resolving: expectNoRequest)
					== .invalid)
		}

		let entered = try #require(entry(SeatView(first, key: "key 1")).seat)
		let moved = try #require(
			entered.checkCommit(
				to: SeatView(first, key: "key 2"), resolving: expectNoRequest
			).seat)
		#expect(
			moved.checkCommit(
				to: SeatView(first, key: "key 2"), resolving: expectNoRequest)
				== .valid(moved))

		func replacement(
			key: String, in context: CredentialContext = thisSession
		) throws -> SeatView {
			SeatView(try newAlice.credential(for: key, in: context), key: key)
		}
		for view in [
			try replacement(key: "key 1"), try replacement(key: "key 2"),
			try replacement(key: "key 3", in: .prejoin),
			try replacement(key: "key 3", in: elsewhere),
			SeatView(
				try alice.credential(for: "key 3", in: thisSession), key: "key 3"),
		] {
			#expect(moved.checkCommit(to: view, resolving: expectNoRequest) == .invalid)
		}
	}

	// MARK: Storage

	@Test("A stored seat decodes to the same seat, in JSON and in CBOR")
	func survivesStorage() throws {
		let first = try alice.credential(for: "key 1")
		let entered = try #require(entry(SeatView(first, key: "key 1")).seat)
		let second = try newAlice.credential(for: "key 2", in: thisSession)
		let replaced = try #require(
			commit(entered, to: SeatView(second, key: "key 2"), successors: newAlice)
				.seat)
		for seat in [entered, replaced] {
			let json = try JSONEncoder().encode(seat)
			#expect(try JSONDecoder().decode(Seat.self, from: json) == seat)
			let cbor = try CborEncoder().encode(seat)
			#expect(try CborDecoder().decode(Seat.self, from: cbor) == seat)
		}

		// A damaged seat, without its keys, is no reason to trap or to accept a leaf.
		var fields = try #require(
			try JSONSerialization.jsonObject(with: JSONEncoder().encode(entered))
				as? [String: Any])
		try #require(fields["keyDigests"] != nil)
		fields["keyDigests"] = [String]()
		let damaged = try JSONDecoder().decode(
			Seat.self, from: JSONSerialization.data(withJSONObject: fields))
		let view = SeatView(first, key: "key 2")
		#expect(commit(entered, to: view).seat != nil)
		#expect(commit(damaged, to: view) == .invalid)
	}
}
