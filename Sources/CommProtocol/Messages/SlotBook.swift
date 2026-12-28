import Foundation

/// A message: every write to it that this member holds, joined by what they replace.
public struct Message: Codable, Hashable, Sendable {
	/// The oldest instance known: the last reference that its author's writes lead to, whether or
	/// not the write it names is held. The author's next write to the message names it in
	/// `replaces`.
	public let oldest: MessageRef
	/// The latest write, which is the message's current state.
	public let latest: Write
	/// Whether two of the writes held differ in more than the salt, the time and what they replace.
	public let isEdited: Bool
	/// The references of the writes held.
	public let instances: Set<MessageRef>
}

extension Message {
	/// Joins two groups of writes to the message whose oldest instance is `oldest`.
	fileprivate init(joining lhs: Message, _ rhs: Message, oldest: MessageRef) {
		self.oldest = oldest
		latest = max(lhs.latest, rhs.latest)
		// If neither is edited, each holds one state only, which is that of its latest write.
		isEdited =
			lhs.isEdited || rhs.isEdited
			|| !lhs.latest.content.hasSameState(as: rhs.latest.content)
		instances = lhs.instances.union(rhs.instances)
	}

	/// The message that `write` alone makes.
	fileprivate init(_ write: Write, oldest: MessageRef) {
		self.oldest = oldest
		latest = write
		isEdited = false
		instances = [write.reference]
	}
}

extension Content {
	/// Returns whether both show the same. A repair does, with its own salt, time and `replaces`.
	fileprivate func hasSameState(as other: Content) -> Bool {
		body == other.body && inReplyTo == other.inReplyTo && fallback == other.fallback
	}
}

/// The messages and reactions of one cohort, across all its threads.
///
/// What it holds depends only on which writes were applied, not on their order.
public struct SlotBook: Codable, Hashable, Sendable {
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
		switch write.content.body.disposition {
		case .render: applyMessage(write)
		case .reaction:
			guard let target = write.content.inReplyTo else { return }
			reactions[target, default: [:]].merge(
				[write.author: write], uniquingKeysWith: max)
		}
	}

	private mutating func applyMessage(_ write: Write) {
		links[write.reference] = Link(
			author: write.author, replaces: write.content.replaces)
		let oldest = oldestInstance(of: write.reference, by: write.author)
		var message = Message(write, oldest: oldest)
		// Until now, held writes that replace this one led no further than its reference.
		for reference in [write.reference, oldest] {
			if let joined = messages[write.author]?.removeValue(forKey: reference) {
				message = Message(joining: message, joined, oldest: oldest)
			}
		}
		messages[write.author, default: [:]][oldest] = message
	}

	/// Returns the last reference that `author`'s writes lead to from `reference`.
	///
	/// This ends: a reference is a hash over the write's own `replaces`, so no write can lead back
	/// to itself.
	private func oldestInstance(of reference: MessageRef, by author: DID) -> MessageRef {
		var oldest = reference
		while let link = links[oldest], link.author == author, let replaced = link.replaces
		{
			oldest = replaced
		}
		return oldest
	}

	/// Every message, in no particular order.
	///
	/// - Complexity: O(*n*) in the number of messages.
	public var all: [Message] {
		messages.values.flatMap(\.values)
	}

	/// Returns the message that `reference` names, or `nil` if the write itself isn't held.
	///
	/// Another write's `replaces` is no proof of who wrote the one it names, so it names nothing
	/// for replies and reactions. A reply to an unknown message is still a message, and a reaction
	/// to one is kept until the message comes.
	public func message(named reference: MessageRef) -> Message? {
		guard let author = links[reference]?.author else { return nil }
		return messages[author]?[oldestInstance(of: reference, by: author)]
	}

	/// Returns each member's reaction to the message that `reference` names, whichever of the
	/// writes held they reacted to.
	///
	/// "A DID has one reaction per message". One that was removed is left out.
	public func reactions(toMessageNamed reference: MessageRef) -> [DID: Write] {
		let instances = message(named: reference)?.instances ?? []
		return instances.reduce(into: [:]) { latest, instance in
			latest.merge(reactions[instance] ?? [:], uniquingKeysWith: max)
		}
		.filter { $0.value.content.body.media != .plainText("") }
	}
}
