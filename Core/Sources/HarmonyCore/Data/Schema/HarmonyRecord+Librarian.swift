import KwiftDB

extension LibrarianAskRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = LibrarianAskRecord
    public var owner: String
    public var ask: String
    public init(owner: String, ask: String) { self.owner = owner; self.ask = ask }
    public var values: [Value] { [.text(owner), .text(ask)] }
  }
  public static var table: HarmonyTable { .librarianAsks }
  public var key: Key { Key(owner: owner, ask: ask) }
}
