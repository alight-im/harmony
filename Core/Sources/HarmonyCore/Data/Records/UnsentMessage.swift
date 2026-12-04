/// A message whose reply failed, taken out of the conversation and kept on
/// it for explicit retry on any device, separate from the current draft.
public struct UnsentMessage: Codable, Sendable, Equatable {
  /// What the person wrote.
  public var text: String
  /// What they attached.
  public var attachments: [AttachmentRecord]

  /// The message to quote again when retrying this turn.
  public var replyTo: String?

  /// Captures the original send without mixing in edits from a later draft.
  public init(text: String, attachments: [AttachmentRecord] = [], replyTo: String? = nil) {
    self.replyTo = replyTo
    self.text = text
    self.attachments = attachments
  }
}
