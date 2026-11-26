import KwiftDB

/// Server-only: how far indexing one account's messages from before the
/// search index got (docs/DATA.md, Search).
public struct SearchBackfillRecord: Codable, Sendable, Equatable, HarmonyRecord {
  public var owner: String
  /// The last conversation indexed, in conversation id order; nil before
  /// the first.
  public var after: String?
  /// Whether every conversation is indexed.
  public var done: Bool

  public init(owner: String, after: String? = nil, done: Bool = false) {
    self.owner = owner
    self.after = after
    self.done = done
  }

  public struct Key: HarmonyKey {
    public typealias Record = SearchBackfillRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }

  public static var table: HarmonyTable { .searchBackfill }
  public var key: Key { Key(owner: owner) }
}
