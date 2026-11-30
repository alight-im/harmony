import KwiftDB

extension ModelUsageRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ModelUsageRecord
    public var owner: String
    public var call: String
    public init(owner: String, call: String) { self.owner = owner; self.call = call }
    public var values: [Value] { [.text(owner), .text(call)] }
  }
  public static var table: HarmonyTable { .modelUsage }
  public var key: Key { Key(owner: owner, call: call) }
}
