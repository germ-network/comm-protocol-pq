import CommProtocol
import Foundation

/// The relays of one test, held to what the protocol requires of a relay.
///
/// Delivery to a grant ends at its expiry, a DID mailbox admits only Welcomes from admitted
/// senders, and entries last until acknowledged or for the absence horizon. The signed payload
/// of a DID-mailbox delivery stands in for the relay specification's.
actor InMemoryRelay: Relay {
	struct SignedWelcome: Codable {
		let sender: String
		let body: Data
	}

	enum Refusal: Error {
		case unknownMailbox, expired, notAdmitted, notAWelcome
	}

	private(set) var now: Date
	/// Senders each recipient admits.
	private let admitted: [String: Set<String>]
	private let isWelcome: @Sendable (Data) -> Bool

	init(
		now: Date, admitted: [String: Set<String>] = [:],
		isWelcome: @escaping @Sendable (Data) -> Bool
	) {
		self.now = now
		self.admitted = admitted
		self.isWelcome = isWelcome
	}

	func advance(by interval: TimeInterval) {
		now += interval
	}

	func mintGrants(_ count: Int, expiry: UInt64, at host: String) throws -> [Grant] {
		fatalError("unimplemented")
	}

	func register(standingGrants: [MailboxKey], at host: String) {
		fatalError("unimplemented")
	}

	func unregister(standingGrants: [MailboxKey], at host: String) {
		fatalError("unimplemented")
	}

	func fetch(from host: String) -> [RelayEntry] {
		fatalError("unimplemented")
	}

	func acknowledge(_ entries: [RelayEntry], at host: String) {
		fatalError("unimplemented")
	}

	func deliver(_ message: Data, to grant: Grant) throws {
		fatalError("unimplemented")
	}

	func deliver(
		_ body: Data, toStandingGrant key: MailboxKey, at host: String
	) throws {
		fatalError("unimplemented")
	}

	func deliver(
		signedWelcome: Data, toDIDMailboxOf recipient: String, at host: String
	) throws {
		fatalError("unimplemented")
	}
}
