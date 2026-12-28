import CommProtocol
import Foundation

/// The relays of one test, held to what the protocol requires of a relay.
///
/// Delivery to a grant ends at its expiry, a DID mailbox admits only Welcomes from admitted
/// senders, and entries last until acknowledged or for the absence horizon. The signed payload
/// of a DID-mailbox delivery stands in for the relay specification's. Each host has one user, so
/// it is not checked against a DID mailbox's recipient.
actor InMemoryRelay: Relay {
	struct SignedWelcome: Codable {
		let sender: String
		let body: Data
	}

	enum Refusal: Error {
		case unknownMailbox, expired, notAdmitted, notAWelcome
	}

	private struct Host {
		var expiries: [MailboxKey: UInt64] = [:]
		var standingGrants: Set<MailboxKey> = []
		var entries: [(entry: RelayEntry, acceptedAt: Date)] = []
	}

	private(set) var now: Date
	private var hosts: [String: Host] = [:]
	/// Makes keys and entry ids unique.
	private var counter: UInt64 = 0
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

	private func accept(_ body: Data, for mailbox: RelayEntry.Mailbox, at host: String) {
		counter += 1
		let entry = RelayEntry(id: String(counter), mailbox: mailbox, body: body)
		hosts[host, default: Host()].entries.append((entry, now))
	}

	func mintGrants(_ count: Int, expiry: UInt64, at host: String) throws -> [Grant] {
		(0..<count).map { _ in
			counter += 1
			let number = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
			let key = MailboxKey(Data(count: 24) + number)!
			hosts[host, default: Host()].expiries[key] = expiry
			return Grant(key: key, host: host, expiry: expiry)
		}
	}

	func register(standingGrants: [MailboxKey], at host: String) {
		hosts[host, default: Host()].standingGrants.formUnion(standingGrants)
	}

	func unregister(standingGrants: [MailboxKey], at host: String) {
		hosts[host]?.standingGrants.subtract(standingGrants)
	}

	func fetch(from host: String) -> [RelayEntry] {
		hosts[host]?.entries.removeAll {
			now.timeIntervalSince($0.acceptedAt) >= Retention.absenceHorizon
		}
		return hosts[host]?.entries.map(\.entry) ?? []
	}

	func acknowledge(_ entries: [RelayEntry], at host: String) {
		hosts[host]?.entries.removeAll { entries.contains($0.entry) }
	}

	func deliver(_ message: Data, to grant: Grant) throws {
		guard let expiry = hosts[grant.host]?.expiries[grant.key] else {
			throw Refusal.unknownMailbox
		}
		guard now.timeIntervalSince1970 < TimeInterval(expiry) else {
			throw Refusal.expired
		}
		accept(message, for: .key(grant.key), at: grant.host)
	}

	func deliver(
		_ body: Data, toStandingGrant key: MailboxKey, at host: String
	) throws {
		guard hosts[host]?.standingGrants.contains(key) == true else {
			throw Refusal.unknownMailbox
		}
		accept(body, for: .key(key), at: host)
	}

	func deliver(
		signedWelcome: Data, toDIDMailboxOf recipient: String, at host: String
	) throws {
		let welcome = try JSONDecoder().decode(SignedWelcome.self, from: signedWelcome)
		guard admitted[recipient]?.contains(welcome.sender) == true else {
			throw Refusal.notAdmitted
		}
		guard isWelcome(welcome.body) else { throw Refusal.notAWelcome }
		accept(signedWelcome, for: .did(welcome.sender), at: host)
	}
}
