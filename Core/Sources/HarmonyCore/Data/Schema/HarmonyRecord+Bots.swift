import KwiftDB

extension BotRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = BotRecord
    public var owner: String
    public var bot: String
    public init(owner: String, bot: String) { self.owner = owner; self.bot = bot }
    public var values: [Value] { [.text(owner), .text(bot)] }
  }

  public static var table: HarmonyTable { .bots }
  public var key: Key { Key(owner: owner, bot: bot) }
}
