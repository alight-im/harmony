import KwiftDB

/// One term of one message in the search index (docs/DATA.md, Search).
///
/// The key orders a term's messages newest first, so a search reads only the
/// newest few hundred rows of each term it looks up, never the whole table.
public struct SearchTermRecord: Codable, Sendable, Equatable, HarmonyRecord {
  public var owner: String
  public var term: String
  /// Reverse creation time then message id: newest first, stable.
  public var position: String
  public var conversation: String
  public var message: String

  public init(owner: String, term: String, message: MessageRecord) {
    self.owner = owner
    self.term = term
    position = Self.position(for: message)
    conversation = message.conversation
    self.message = message.message
  }

  /// Fixed-width reverse creation time, then the message id.
  public static func position(for message: MessageRecord) -> String {
    let reversed = String(UInt64.max - UInt64(bitPattern: message.created), radix: 16)
    return String(repeating: "0", count: max(0, 16 - reversed.count)) + reversed + ":" + message.message
  }

  public struct Key: HarmonyKey {
    public typealias Record = SearchTermRecord
    public var owner: String
    public var term: String
    public var position: String
    public init(owner: String, term: String, position: String) {
      self.owner = owner
      self.term = term
      self.position = position
    }
    public var values: [Value] { [.text(owner), .text(term), .text(position)] }
  }

  public static var table: HarmonyTable { .searchTerms }
  public var key: Key { Key(owner: owner, term: term, position: position) }
}
