import Foundation

/// When the composer may send, and what it sends.
enum ComposerRules {
  /// The text to send: the draft without surrounding whitespace.
  static func outgoing(_ draft: String) -> String {
    draft.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Replies keep the original conversation draft intact, even before
  /// the first message creates the conversation record.
  static func draftKey(conversation: String, replyingTo: String?) -> String {
    guard let replyingTo else { return conversation }
    return "reply.\(conversation.utf8.count).\(conversation).\(replyingTo)"
  }

  /// Whether the send button is live.
  ///
  /// - Parameters:
  ///   - draft: The text in the field.
  ///   - isReplying: A reply is queued or streaming. A send queues its reply
  ///     locally at once, so this also covers a send the server has not
  ///     answered yet: the composer never waits on the network. While a reply
  ///     runs, text goes into it (``steers(isReplying:)``, docs/DATA.md,
  ///     Steering) and files wait for the next message.
  ///   - hasAttachments: Files wait in the composer, which may go without text.
  static func canSend(draft: String, isReplying: Bool, hasAttachments: Bool = false, replyingTo: String? = nil) -> Bool {
    // Steering has no quote field. Never silently turn a reply into a steer.
    if isReplying && replyingTo != nil { return false }
    if isReplying { return !outgoing(draft).isEmpty && !hasAttachments }
    return !outgoing(draft).isEmpty || hasAttachments
  }

  /// Whether a send goes into the running reply instead of starting one.
  static func steers(isReplying: Bool) -> Bool { isReplying }

  /// Whether the action button stops a reply instead of sending: while a
  /// reply runs and there is nothing to send into it.
  static func stops(isReplying: Bool, draft: String = "") -> Bool { isReplying && outgoing(draft).isEmpty }
}
