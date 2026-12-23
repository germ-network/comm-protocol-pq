import Foundation

/// A message: every write to it that this member holds, joined by what they replace.
struct Message: Codable, Hashable, Sendable {
	/// The oldest instance known: the last reference that its author's writes lead to, whether or
	/// not the write it names is held. The author's next write to the message names it in
	/// `replaces`.
	let oldest: MessageRef
	/// The latest write, which is the message's current state.
	let latest: Write
	/// Whether two of the writes held differ in more than the salt, the time and what they replace.
	let isEdited: Bool
	/// The references of the writes held.
	let instances: Set<MessageRef>
}

/// The messages and reactions of one cohort, across all its threads.
///
/// What it holds depends only on which writes were applied, not on their order.
struct SlotBook: Codable, Hashable, Sendable {
	/// What is needed of a held write to follow its `replaces`.
	private struct Link: Codable, Hashable {
		let author: DID
		let replaces: MessageRef?
	}

	/// By author, then by oldest instance.
	private var messages: [DID: [MessageRef: Message]] = [:]
	/// Every write to a message that is held, by its reference.
	private var links: [MessageRef: Link] = [:]
	/// The latest write of each reaction, by the reference it targets and then by who reacted.
	private var reactions: [MessageRef: [DID: Write]] = [:]

	/// Creates a book without messages.
	init() {}

	/// Applies `write` to the message or reaction it is for, which it creates if need be.
	///
	/// The latest write wins. A reaction without `inReplyTo` is ignored.
	///
	/// A write only reaches its author's own message or reaction: "a write naming another member's
	/// message, seen or not, cannot claim that member's slot."
	mutating func apply(_ write: Write) {
		fatalError("not implemented")
	}

	/// Returns the message that `reference` names, or `nil` if the write itself isn't held.
	///
	/// Another write's `replaces` is no proof of who wrote the one it names, so it names nothing
	/// for replies and reactions. A reply to an unknown message is still a message, and a reaction
	/// to one is kept until the message comes.
	func message(named reference: MessageRef) -> Message? {
		fatalError("not implemented")
	}

	/// Returns each member's reaction to the message that `reference` names, whichever of the
	/// writes held they reacted to.
	///
	/// "A DID has one reaction per message". One that was removed is left out.
	func reactions(toMessageNamed reference: MessageRef) -> [DID: Write] {
		fatalError("not implemented")
	}
}
