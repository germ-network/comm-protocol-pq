import Foundation

/// An issuer's grants and standing grants that are registered at its relay and not yet handed
/// out.
///
/// The application fills it in batches, at randomized times unrelated to any delivery, so that
/// the relay cannot tie a registration to the delivery it answers. Filling it when a draw
/// comes up short would tie the two.
///
/// Store the pool no later than a `GrantBook` topped up from it, or a crash between the two
/// hands one grant to two members.
public struct GrantPool: Codable, Sendable {
	/// The relay the issuer's KeyPackage record names, where new grants are minted.
	public private(set) var relay: String
	public private(set) var standingGrants: [MailboxKey] = []
	private var grants: [Grant] = []
	/// The latest expiry minted at each relay, 0 if none was.
	private var lastExpiries: [String: UInt64]

	public init(relay: String) {
		self.relay = relay
		lastExpiries = [relay: 0]
	}

	/// Returns how many grants to mint for the pool to hold `size` that would count toward a
	/// member's supply.
	public func shortfall(below size: Int, now: Date) -> Int {
		fatalError("unimplemented")
	}

	/// Adds a batch the relay has registered.
	///
	/// A grant minted at a relay that has since been replaced is not handed out, but extends
	/// how long that relay has to accept.
	public mutating func add(_ batch: [Grant]) {
		fatalError("unimplemented")
	}

	/// Adds a batch of standing grants the relay has registered.
	public mutating func add(standingGrants batch: [MailboxKey]) {
		fatalError("unimplemented")
	}

	/// Removes and returns a standing grant for a new cohort, or `nil` if none is left.
	public mutating func takeStandingGrant() -> MailboxKey? {
		fatalError("unimplemented")
	}

	/// Removes and returns up to `count` grants, soonest-expiring first, that count toward a
	/// member's supply.
	mutating func draw(_ count: Int, now: Date) -> [Grant] {
		fatalError("unimplemented")
	}

	// MARK: Relay change

	/// Hands out only grants minted at `host` from now on.
	///
	/// Before naming `host` in the KeyPackage record, the application registers there every
	/// standing grant in this pool and in each `GrantBook`.
	public mutating func changeRelay(to host: String) {
		fatalError("unimplemented")
	}

	/// The relays named earlier, each with when the last grant minted there expires.
	///
	/// Each has to accept deliveries until then, and is then fetched from until drained.
	public var formerRelays: [String: Date] {
		fatalError("unimplemented")
	}

	/// Forgets a former relay that has been drained after its last grant expired.
	public mutating func forgetFormerRelay(_ host: String) {
		fatalError("unimplemented")
	}
}
