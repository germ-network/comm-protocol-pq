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
		fatalError("not implemented")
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
		fatalError("not implemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("not implemented")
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
		fatalError("not implemented")
	}

	func encode(to encoder: any Encoder) throws {
		fatalError("not implemented")
	}
}
