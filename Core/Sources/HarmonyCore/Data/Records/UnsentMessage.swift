/// A message whose reply failed, taken out of the conversation and kept on
/// it so every device puts it back in the composer (`conversations.unsent`).
public struct UnsentMessage: Codable, Sendable, Equatable {
  /// What the person wrote.
  public var text: String
  /// What they attached.
  public var attachments: [AttachmentRecord]

  public init(text: String, attachments: [AttachmentRecord] = []) {
    self.text = text
    self.attachments = attachments
  }
}
