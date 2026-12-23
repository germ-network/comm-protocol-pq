import Foundation

extension Conversation {
	// MARK: Sending

	/// Sends `content` on the active session: adds it to `messages` and `deliveries`.
	///
	/// - Parameters:
	///   - thread: The thread to send it in, or `nil` for the default one. A further write to a
	///     message moves the message to it.
	///   - pool: Tops up the peer's grants. Store it no later than the conversation.
	/// - Returns: What names the write.
	/// - Throws: `ConversationError`, or an error of the scheme.
	@discardableResult
	public mutating func send(
		_ content: Content, in thread: ThreadID? = nil, drawingOn pool: inout GrantPool,
		now: Date
	) throws -> MessageRef {
		fatalError("unimplemented")
	}

	/// Returns what is known of the fate of a write this member sent, or `nil` if it sent none
	/// with that reference.
	public func deliveryState(of write: MessageRef) -> DeliveryState? {
		deliveryStates[write]
	}

	// MARK: Receiving

	/// Takes a body that was delivered to a mailbox of this conversation, whether a message or a
	/// Welcome.
	///
	/// A message goes to `messages`, or if its session is over to `doubtfulWrites`. What can't be
	/// taken yet is held, and tried again by each call that could change that. A Welcome goes to
	/// `welcomes`.
	///
	/// Acknowledge it to the relay once the conversation is stored.
	///
	/// - Parameter key: The key of the mailbox. A body at one that isn't in `grants.ownMailboxKeys` is
	///   ignored.
	public mutating func receive(
		_ body: Data, at key: MailboxKey, by scheme: some SessionScheme<Group>, now: Date
	) {
		fatalError("unimplemented")
	}

	/// Takes a Welcome that came another way than to a mailbox of this conversation.
	///
	/// - Parameter welcome: The Welcome. The relay's signed payload is taken off.
	public mutating func receive(
		welcome: Data, through route: WelcomeRoute, by scheme: some SessionScheme<Group>,
		now: Date
	) {
		fatalError("unimplemented")
	}

	/// Moves one of `doubtfulWrites` to `messages`, where it ranks by the identity key that its
	/// session was formed with. Does nothing if `write` isn't one of them.
	public mutating func show(_ write: Write) {
		fatalError("unimplemented")
	}

	// MARK: Waiting

	/// Since when messages have been waiting that no session formed later replaces, or `nil` if none
	/// is.
	///
	/// If a Welcome is pending, they may be waiting for that. Otherwise read the peer's records again
	/// and call `refresh`. After a wait of the application's choosing, start a new session; the
	/// messages stay held (spec section 14.11).
	public var stalledSince: Date? {
		fatalError("unimplemented")
	}

	/// Discards what nothing can still need: whatever was held for an absence horizon, the sessions
	/// out of use for as long, and Welcomes that it is too late to deliver.
	///
	/// Every call that receives or reads records does it too. Call it now and then in a conversation
	/// where nothing arrives.
	public mutating func discardExpired(now: Date) {
		fatalError("unimplemented")
	}
}
