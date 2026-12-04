/// Arguments of `harmony-bot-save`: creates or changes one bot definition.
///
/// There is no owner: the server derives it from the caller's sign-in
/// (docs/DATA.md, Rules). A Chat Bot is always `BotRecord.chatID`; an Agent
/// Bot has any other id, which the caller generates.
public struct BotSave: Codable, Sendable, Equatable {
  /// The bot's id: `BotRecord.chatID` for the Chat Bot, else an Agent Bot's id.
  public var bot: String
  public var kind: BotRecord.Kind
  public var name: String
  public var instructions: String
  /// New Chat Bots require explicit activation. A nil value preserves an existing setting or enables a new task.
  public var enabled: Bool?
  public var at: Int64

  public init(bot: String, kind: BotRecord.Kind, name: String, instructions: String, enabled: Bool? = nil, at: Int64) {
    self.bot = bot
    self.kind = kind
    self.name = name
    self.instructions = instructions
    self.enabled = enabled
    self.at = at
  }
}
