/// Arguments of `harmony-message-tapback`: puts an emoji on one bubble of a
/// message, in place of the one it had, or takes it off.
public struct MessageTapbackSave: Codable, Sendable, Equatable {
  public var conversation: String
  public var message: String
  /// Which bubble of the message, counted from 0.
  public var bubble: Int
  /// One emoji; nil takes the bubble's tapback off.
  public var emoji: String?

  public init(conversation: String, message: String, bubble: Int, emoji: String?) {
    self.conversation = conversation
    self.message = message
    self.bubble = bubble
    self.emoji = emoji
  }
}
