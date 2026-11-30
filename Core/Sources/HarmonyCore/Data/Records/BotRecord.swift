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
