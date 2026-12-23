import Crypto
import Foundation

/// A member's leaf in a 1:1 session, and the group it is in, as MLS shows them.
///
/// MLS has checked its own rules first, among them that whoever moved the leaf to `key` held the
/// key before it. SlimMLS references in the leaf are resolved, and a leaf with one that isn't
/// is held, not checked here.
public struct SeatView: Hashable, Sendable {
	/// The group's `group_id`.
	let groupID: Data
	/// All of `credential_types` in the group's `required_capabilities` extension.
	let requiredCredentialTypes: Set<UInt16>
	/// The `credential_type` of the leaf's credential.
	let credentialType: UInt16
	/// The content of the credential's `leaf_credential<V>`, without the length before it.
	let credential: Data
	/// The leaf's `signature_key`.
	let key: Data
	/// The TLS SignatureScheme code of the signature algorithm in the group's ciphersuite.
	let keyScheme: UInt16

	/// Creates the view of a leaf that MLS has checked.
	package init(
		groupID: Data, requiredCredentialTypes: Set<UInt16>, credentialType: UInt16,
		credential: Data, key: Data, keyScheme: UInt16
	) {
		self.groupID = groupID
		self.requiredCredentialTypes = requiredCredentialTypes
		self.credentialType = credentialType
		self.credential = credential
		self.key = key
		self.keyScheme = keyScheme
	}
}

/// What a member keeps about one leaf of a 1:1 session, its own included, to check the next
/// commit from that leaf.
///
/// A later leaf key is bound only by the key before it, so nobody can check a leaf again from
/// the group alone. Store this with the group, and carry both in a "restore or a move to a new
/// device" (spec section 8.1).
struct Seat: Codable, Hashable, Sendable {
	/// The credential that the leaf presents.
	let credential: LeafCredential
	/// The descriptor that `credential` names.
	///
	/// All that the leaf has presented are in its lineage.
	let descriptor: IdentityDescriptor
	/// The SHA-256 digest of each key the leaf has held, in order, so that the last is of its
	/// current key. A leaf that has only one has not made a commit with an UpdatePath.
	private let keyDigests: [Data]
}

/// Whether a leaf is valid (spec section 8.4).
///
/// It depends on the group and the descriptors its credentials name, never on a clock, a pin or
/// the key directory, so all members reach the same one.
enum SeatVerdict: Hashable, Sendable {
	/// The leaf is valid. Keep this seat in place of the one before.
	case valid(Seat)
	/// The leaf breaks a rule, whatever the member learns later.
	case invalid
	/// The leaf breaks no rule that can be checked without the descriptor of this reference.
	///
	/// Hold the commit or Welcome, fetch the key record again, and check again. "An unresolvable
	/// reference never makes a credential invalid".
	case unresolved(IdentityDescriptorRef)
}

extension Seat {
	/// Checks a leaf that the session is founded with.
	///
	/// No leaf enters later: the roster is fixed, and members "MUST reject external commits"
	/// (spec section 8).
	///
	/// - Parameters:
	///   - view: The leaf as it is in its member's KeyPackage.
	///   - other: The seat of the session's other leaf, or `nil` for the first of the two. Two
	///     leaves with one claim are invalid, so the second waits while the first is unresolved.
	///   - resolve: Returns the descriptor of a reference, or `nil` if the member doesn't have it.
	static func checkEntry(
		of view: SeatView, beside other: Seat?,
		resolving resolve: (IdentityDescriptorRef) -> IdentityDescriptor?
	) -> SeatVerdict {
		guard let credential = view.checkedCredential,
			credential.context == .prejoin
				|| credential.context == .oneToOne(groupID: view.groupID)
		else { return .invalid }
		guard let descriptor = resolve(credential.descriptor),
			descriptor.reference == credential.descriptor
		else { return .unresolved(credential.descriptor) }
		guard credential.isSigned(by: descriptor, for: view.key),
			descriptor.claim != other?.descriptor.claim
		else { return .invalid }
		return .valid(
			Seat(
				credential: credential, descriptor: descriptor,
				keyDigests: [view.keyDigest]))
	}

	/// Checks the leaf that this seat's member moves to in a commit with an UpdatePath.
	///
	/// A member's own commit needs a new key pair each time it changes the leaf key: it "MUST NOT
	/// move its leaf to a key it has published in a KeyPackage; the other member cannot check
	/// this", and neither does this.
	///
	/// - Parameters:
	///   - view: The leaf as the commit leaves it.
	///   - resolve: Returns the descriptor of a reference, or `nil` if the member doesn't have it.
	func checkCommit(
		to view: SeatView,
		resolving resolve: (IdentityDescriptorRef) -> IdentityDescriptor?
	) -> SeatVerdict {
		guard let credential = view.checkedCredential, let currentKey = keyDigests.last
		else { return .invalid }
		let key = view.keyDigest
		let isKept = credential == self.credential
		if key == currentKey {
			return isKept && keyDigests.count > 1 ? .valid(self) : .invalid
		}
		guard !keyDigests.contains(key) else { return .invalid }
		if isKept {
			return .valid(
				Seat(
					credential: credential, descriptor: descriptor,
					keyDigests: keyDigests + [key]))
		}

		guard credential.descriptor != self.credential.descriptor,
			credential.context == .oneToOne(groupID: view.groupID)
		else { return .invalid }
		guard let successor = resolve(credential.descriptor),
			successor.reference == credential.descriptor
		else { return .unresolved(credential.descriptor) }
		guard credential.isSigned(by: successor, for: view.key),
			successor.claim == descriptor.claim,
			successor.lineageID == descriptor.lineageID,
			successor.depth > descriptor.depth
		else { return .invalid }
		return .valid(
			Seat(
				credential: credential, descriptor: successor,
				keyDigests: keyDigests + [key]))
	}
}

extension SeatView {
	/// The leaf's credential, or `nil` if the leaf breaks a rule that needs neither the
	/// credential's descriptor nor the leaf's seat.
	fileprivate var checkedCredential: LeafCredential? {
		guard requiredCredentialTypes.contains(credentialType),
			let credential = try? StrictCBOR.decodeCanonical(
				LeafCredential.self, from: credential),
			credential.descriptor.suite.credentialType == credentialType,
			credential.leafKeyScheme == keyScheme
		else { return nil }
		return credential
	}

	fileprivate var keyDigest: Data {
		Data(SHA256.hash(data: key))
	}
}
