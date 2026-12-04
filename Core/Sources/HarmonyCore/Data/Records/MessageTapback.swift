/// The person's emoji on one bubble of a message, as in Messages.
public struct MessageTapback: Codable, Sendable, Equatable {
  /// Which bubble of the message it is on, counted from 0: the Bot thread
  /// shows each paragraph of a reply as its own.
  public let bubble: Int
  /// One emoji.
  public let emoji: String

  public init(bubble: Int, emoji: String) {
    self.bubble = bubble
    self.emoji = emoji
  }
}

extension MessageRecord {
  /// The person's tapbacks, at most one for each bubble.
  public var tapbacks: [MessageTapback] { blocks.first?.tapbacks ?? [] }
}
