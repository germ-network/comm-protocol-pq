import Foundation

/// How long what an absent party may still need is kept.
public enum Retention {
	/// The absence horizon: how long a relay keeps an entry it accepted. It also bounds how
	/// long a sender keeps a commit for re-sending, an issuer keeps a replaced standing grant
	/// registered, and an owner keeps a replaced KeyPackage's private keys.
	public static let absenceHorizon: TimeInterval = 90 * 86_400

	/// Returns when to delete the private keys of a KeyPackage that this member has replaced, at the
	/// latest: "once the absence horizon has passed since" one day after the replacement (spec section
	/// 6.1.3).
	///
	/// Delete them sooner if every mailbox was drained since, in a drain that started at least one day
	/// after the replacement: no initiator may deliver a Welcome to that KeyPackage by then. That is
	/// each mailbox in every conversation's `grants.ownMailboxKeys`, the DID mailboxes, and those of the
	/// predecessor protocol's grants, and what they held was passed to `Conversation.receive`.
	///
	/// - Parameter replacedAt: When the write that replaced it was applied, or any later time. If a
	///   write seems to have failed, its KeyPackage may have been published too: keep its keys as
	///   well, and count from when this member's own records show another.
	public static func keyDeletionDeadline(
		forKeyPackageReplacedAt replacedAt: Date
	) -> Date {
		replacedAt + 86_400 + absenceHorizon
	}
}

/// A client of the relays that store and forward this protocol's ciphertexts.
///
/// A conforming type implements the relay specification: deriving a mailbox's address from its
/// key and authenticating each request. Delivery is not guaranteed; acknowledgements above the
/// relay make it reliable.
public protocol Relay: Sendable {
	// MARK: The user's own relay

	/// Mints and registers `count` grants that expire at `expiry`.
	func mintGrants(_ count: Int, expiry: UInt64, at host: String) async throws -> [Grant]

	/// Registers keys the user made, or already has registered at another relay.
	func register(standingGrants: [MailboxKey], at host: String) async throws

	/// Stops accepting deliveries to `standingGrants`.
	func unregister(standingGrants: [MailboxKey], at host: String) async throws

	/// Returns the entries that have not been acknowledged.
	func fetch(from host: String) async throws -> [RelayEntry]

	/// Lets the relay delete `entries`.
	func acknowledge(_ entries: [RelayEntry], at host: String) async throws

	// MARK: A peer's relay

	/// Delivers a session message to a grant's mailbox.
	func deliver(_ message: Data, to grant: Grant) async throws

	/// Delivers a session message or a Welcome through a standing grant.
	///
	/// - Parameter host: the relay the issuer's KeyPackage record names.
	func deliver(
		_ body: Data, toStandingGrant key: MailboxKey, at host: String
	) async throws

	/// Delivers a session message or a Welcome to the mailbox `recipient` keeps for the sender's
	/// DID.
	///
	/// - Parameters:
	///   - signedBody: the relay specification's payload, signed under the sender's current
	///     identity key.
	///   - host: the relay the recipient's KeyPackage record names.
	func deliver(
		signedBody: Data, toDIDMailboxOf recipient: DID, at host: String
	) async throws
}

/// A ciphertext a relay holds for its recipient.
public struct RelayEntry: Hashable, Sendable {
	/// Which of the recipient's mailboxes an entry was delivered to.
	public enum Mailbox: Hashable, Sendable {
		/// A grant's or a standing grant's.
		case key(MailboxKey)
		/// The DID mailbox of this sender.
		case did(DID)
	}

	/// The relay's name for the entry, unique within its mailbox.
	public let id: String
	/// The mailbox the entry was delivered to.
	public let mailbox: Mailbox
	/// The ciphertext, or for a DID mailbox the signed payload, as delivered.
	public let body: Data

	/// Creates an entry as fetched from a relay.
	public init(id: String, mailbox: Mailbox, body: Data) {
		self.id = id
		self.mailbox = mailbox
		self.body = body
	}
}
