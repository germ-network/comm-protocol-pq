import Foundation

/// The whole state that one write gives a message or a reaction.
///
/// `CohortEnvelope.content` carries it encoded. Read that with `Write`, which also derives the
/// reference that later writes name it by.
struct Content: Hashable, Sendable {
	/// Random bytes that keep the references of identical messages apart.
	let salt: Data
	/// When the sender says it sent this, in milliseconds since 1970. It orders nothing.
	let sentAt: UInt64
	/// The message or reaction itself.
	let body: Body
	/// The message this answers, or the one a reaction is to.
	let inReplyTo: MessageRef?
	/// For a further write to a message, its oldest instance: `Message.oldest`.
	let replaces: MessageRef?
	/// Plain text to show where `body` can't be rendered.
	let fallback: String?

	/// Creates a content to send, or returns `nil` unless `salt` is 16 bytes. Choose it at random
	/// for every write.
	init?(
		salt: Data, sentAt: UInt64, body: Body, inReplyTo: MessageRef? = nil,
		replaces: MessageRef? = nil, fallback: String? = nil
	) {
		guard salt.count == 16 else { return nil }
		self.salt = Data(salt)
		self.sentAt = sentAt
		self.body = body
		self.inReplyTo = inReplyTo
		self.replaces = replaces
		self.fallback = fallback
	}
}

/// Decoding fails for a write that a receiver ignores: one that breaks the format, or whose
/// audio body has `content` or lacks `external`.
extension Content: Codable {
	enum CodingKeys: Int, CodingKey {
		case salt = 1
		case sentAt = 2
		case body = 3
		case inReplyTo = 4
		case replaces = 5
		case fallback = 6
	}

	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		guard
			let content = Self(
				salt: try container.superDecoder(forKey: .salt).byteString(),
				sentAt: try container.decode(UInt64.self, forKey: .sentAt),
				body: try container.decode(Body.self, forKey: .body),
				inReplyTo: try container.decodeOptional(
					MessageRef.self, forKey: .inReplyTo),
				replaces: try container.decodeOptional(
					MessageRef.self, forKey: .replaces),
				fallback: try container.decodeOptional(
					String.self, forKey: .fallback))
		else {
			throw DecodingError.dataCorruptedError(
				forKey: .salt, in: container,
				debugDescription: "A salt is 16 bytes.")
		}
		self = content
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(salt, forKey: .salt)
		try container.encode(sentAt, forKey: .sentAt)
		try container.encode(body, forKey: .body)
		try container.encodeIfPresent(inReplyTo, forKey: .inReplyTo)
		try container.encodeIfPresent(replaces, forKey: .replaces)
		try container.encodeIfPresent(fallback, forKey: .fallback)
	}
}

/// What a write shows, and whether as a message or as a reaction.
struct Body: Hashable, Sendable {
	enum Disposition: UInt64, Sendable {
		/// A message.
		case render = 1
		/// A reaction to the message `Content.inReplyTo` names.
		case reaction = 2
	}

	/// The media, by content type (spec section 13.3).
	enum Media: Hashable, Sendable {
		case plainText(String)
		/// GitHub-flavored Markdown with MIMI's mentions.
		case markdown(String)
		/// Opus in Ogg.
		case audio(Attachment, AudioParams?)
		/// A type this version doesn't know, or text that is missing or isn't UTF-8. Show
		/// `Content.fallback`.
		case unrenderable(type: UInt64)
	}

	let media: Media
	let disposition: Disposition

	/// Creates a body that shows `media` as a message, unless another disposition is given.
	init(_ media: Media, disposition: Disposition = .render) {
		self.media = media
		self.disposition = disposition
	}
}

extension Body: Codable {
	enum CodingKeys: Int, CodingKey {
		case type = 1
		case disposition = 2
		case content = 3
		case external = 4
		case params = 5
	}

	init(from decoder: any Decoder) throws {
		let container = try decoder.integerKeyedContainer(keyedBy: CodingKeys.self)
		// Every key is read whatever the type, so that receivers that know different types
		// ignore the same writes.
		let type = try container.decode(UInt64.self, forKey: .type)
		let disposition = try container.decode(UInt64.self, forKey: .disposition)
		let content =
			container.contains(.content)
			? try container.superDecoder(forKey: .content).byteString() : nil
		let external = try container.decodeOptional(Attachment.self, forKey: .external)
		let params = try container.decodeOptional(AudioParams.self, forKey: .params)

		let text = content.flatMap { String(validating: $0, as: UTF8.self) }
		media =
			switch (type, text) {
			case (1, let text?): .plainText(text)
			case (2, let text?): .markdown(text)
			case (3, _):
				if let external, content == nil {
					.audio(external, params)
				} else {
					throw DecodingError.dataCorrupted(
						.init(
							codingPath: decoder.codingPath,
							debugDescription:
								"An audio body has an attachment and no content."
						))
				}
			default: .unrenderable(type: type)
			}
		self.disposition = Disposition(rawValue: disposition) ?? .render
	}

	func encode(to encoder: any Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(disposition.rawValue, forKey: .disposition)
		switch media {
		case .plainText(let text):
			try container.encode(UInt64(1), forKey: .type)
			try container.encode(Data(text.utf8), forKey: .content)
		case .markdown(let text):
			try container.encode(UInt64(2), forKey: .type)
			try container.encode(Data(text.utf8), forKey: .content)
		case .audio(let external, let params):
			try container.encode(UInt64(3), forKey: .type)
			try container.encode(external, forKey: .external)
			try container.encodeIfPresent(params, forKey: .params)
		case .unrenderable(let type):
			try container.encode(type, forKey: .type)
		}
	}
}
