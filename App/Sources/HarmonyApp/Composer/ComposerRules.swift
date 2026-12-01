import Foundation

/// When the composer may send, and what it sends.
enum ComposerRules {
  /// The text to send: the draft without surrounding whitespace.
  static func outgoing(_ draft: String) -> String {
    draft.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Whether the send button is live.
  ///
  /// - Parameters:
  ///   - draft: The text in the field.
  ///   - isReplying: A reply is queued or streaming; sending would be refused.
  ///     A send queues its reply locally at once, so this also covers a send
  ///     the server has not answered yet: the composer never waits on the
  ///     network.
  ///   - hasAttachments: Files wait in the composer, which may go without text.
  static func canSend(draft: String, isReplying: Bool, hasAttachments: Bool = false) -> Bool {
    (!outgoing(draft).isEmpty || hasAttachments) && !isReplying
  }

  /// Whether the action button stops a reply instead of sending.
  static func stops(isReplying: Bool) -> Bool { isReplying }
}
