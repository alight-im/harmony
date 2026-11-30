import KwiftDB

/// A pending Agent Bot wake. Its identity is the scheduled occurrence, not the
/// worker's attempt time. Keep that identity when a receiver is added.
public struct BotWakeRecord: HarmonyRecord, Codable, Sendable, Equatable {
  public struct Key: HarmonyKey {
    public typealias Record = BotWakeRecord
    public let owner: String
    public let bot: String
    public let timer: String
    public let due: Int64

    public init(owner: String, bot: String, timer: String, due: Int64) {
      self.owner = owner
      self.bot = bot
      self.timer = timer
      self.due = due
    }

    public var values: [Value] { [.text(owner), .text(bot), .text(timer), .number(Number(due))] }
  }

  public let owner: String
  public let bot: String
  public let timer: String
  public let due: Int64
  public let created: Int64

  public init(owner: String, bot: String, timer: String, due: Int64, created: Int64) {
    self.owner = owner
    self.bot = bot
    self.timer = timer
    self.due = due
    self.created = created
  }

  public static var table: HarmonyTable { .botWakes }
  public var key: Key { Key(owner: owner, bot: bot, timer: timer, due: due) }
}
