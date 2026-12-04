/// A durable bot definition, separate from conversations and runtime instances.
public struct BotRecord: Codable, Sendable, Equatable, Identifiable {
  public enum Kind: String, Codable, Sendable {
    case agent
    case chat
  }

  public var owner: String
  public var bot: String
  public var kind: Kind
  public var name: String
  public var instructions: String
  public var enabled: Bool
  public var created: Int64
  public var updated: Int64

  public var id: String { bot }

  /// Chat Bots use a fixed ID under the owner key; Agent Bots use generated IDs.
  public static let chatID = "chat"

  /// The name displayed before the owner gives the Chat Bot a name.
  public static let defaultName = "Harmony"

  /// The single Chat Bot thread within the authenticated owner’s partition.
  public static let chatConversationID = prefix + chatID

  /// Stable across renames, pauses and devices. Only a Bot can create this thread.
  public var conversationID: String { Self.conversationID(for: bot) }

  /// The private thread for an owner-relative Bot id.
  public static func conversationID(for bot: String) -> String { prefix + bot }

  static let prefix = "bot."

  /// The reserved conversation for a freshly saved definition.
  var newThread: ConversationRecord {
    ConversationRecord(owner: owner, conversation: conversationID, title: name,
      kind: kind == .chat ? .chat : .work, created: created, updated: updated)
  }

  /// Returns the Bot whose private thread uses this reserved identifier.
  public static func id(forConversation id: String) -> String? {
    guard id.hasPrefix(prefix) else { return nil }
    return String(id.dropFirst(prefix.count))
  }

  public init(owner: String, bot: String, kind: Kind, name: String, instructions: String, enabled: Bool = true,
              created: Int64, updated: Int64) {
    self.owner = owner
    self.bot = bot
    self.kind = kind
    self.name = name
    self.instructions = instructions
    self.enabled = enabled
    self.created = created
    self.updated = updated
  }
}
