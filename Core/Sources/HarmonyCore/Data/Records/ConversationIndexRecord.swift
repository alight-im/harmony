import KwiftDB

/// Ordered, lightweight navigation entry. The key sorts newest chats first
/// without reading the conversations table or subscribing to their messages.
public struct ConversationIndexRecord: Codable, Sendable, Equatable, HarmonyRecord {
  public var owner: String
  public var position: String
  public var conversation: ConversationRecord

  public init(_ conversation: ConversationRecord) {
    owner = conversation.owner
    position = Self.position(for: conversation)
    self.conversation = conversation
  }

  /// Fixed-width reverse timestamp, then UUID, for stable keyset pagination.
  public static func position(for record: ConversationRecord) -> String {
    position(at: record.updated, id: record.conversation)
  }

  static func position(at time: Int64, id: String) -> String {
    let reversed = UInt64.max - UInt64(bitPattern: time)
    return String(reversed, radix: 16).leftPadding(to: 16) + ":" + id
  }

  public struct Key: HarmonyKey {
    public typealias Record = ConversationIndexRecord
    public var owner: String
    public var position: String
    public init(owner: String, position: String) { self.owner = owner; self.position = position }
    public var values: [Value] { [.text(owner), .text(position)] }
  }

  public static var table: HarmonyTable { .conversationIndex }
  public var key: Key { Key(owner: owner, position: position) }
}

private extension String {
  func leftPadding(to width: Int) -> String {
    String(repeating: "0", count: max(0, width - count)) + self
  }
}
