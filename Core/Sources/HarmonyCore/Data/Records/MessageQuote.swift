/// A bounded excerpt of a sent turn. The server takes this from the
/// authenticated conversation, never from a client-supplied preview.
public struct MessageQuote: Codable, Sendable, Equatable {
  /// The source message in the same conversation.
  public let message: String
  /// Who wrote the quoted text.
  public let role: MessageRole
  /// Plain display text or the name of the first attachment.
  public let excerpt: String

  /// An app makes one only to draw a message before the server has stored it.
  public init(_ source: MessageRecord) {
    message = source.message
    role = source.role
    let content = source.text.isEmpty
      ? source.attachments.first?.filename ?? ""
      : source.role == .assistant ? BotMutations.bubbles(of: source.text).joined(separator: "\n\n") : source.text
    excerpt = String(decoding: content.utf8.prefix(2048), as: UTF8.self)
  }
}

extension MessageRecord {
  /// The turn being replied to, independent of the conversation tree's parent.
  public var quote: MessageQuote? { role == .user ? blocks.first?.quote : nil }

  /// Carries the reference into a model turn while keeping the displayed draft unchanged.
  public var textForReply: String {
    guard let quote else { return text }
    let quoted = quote.excerpt.split(separator: "\n", omittingEmptySubsequences: false)
      .map { "> " + $0 }.joined(separator: "\n")
    return "Replying to \(quote.role.rawValue):\n\(quoted)\n\n\(text)"
  }
}
