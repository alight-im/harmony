import Foundation

/// What the Chat Bot keeps an eye on for the person: what they wish for, wait
/// for or love, one dated line each. The librarian adds to it after every
/// message, and the Bot works from it on its own and ticks entries off
/// (docs, Bots, The watch list).
///
/// It is a memory page the person can read and edit but not delete. No
/// conversation is given it or told of its changes: it is the Bot's.
public enum BotWatchList {
  /// The page's id.
  public static let pageID = "for-your-bot"
  static let title = "For your Bot"
  static let summary = "What your Bot keeps an eye on for you."
  /// The most entries kept; the oldest go first. The Bot reads them all.
  static let mostEntries = 60
  /// The most characters of one entry.
  static let longestEntry = 300

  /// Entries to add and entries that are settled.
  public struct Change: Codable, Sendable {
    public var owner: String
    /// What to look for and why the person cares, without a date.
    public var add: [String]
    /// Entries to take off, as the list shows them or a clear part of them.
    public var done: [String]
    public var at: Int64

    public init(owner: String, add: [String] = [], done: [String] = [], at: Int64) {
      self.owner = owner
      self.add = add
      self.done = done
      self.at = at
    }
  }

  /// Applies `change` in one transaction, so what the librarian and the Bot
  /// write at the same time is never lost, and answers the list after it. An
  /// account without a Bot keeps none.
  public static func apply(_ change: Change, rows: HarmonyRows) async throws -> String {
    let owner = change.owner
    guard try await rows.find(BotRecord.Key(owner: owner, bot: BotRecord.chatID)) != nil else { return "" }
    let key = MemoryPageRecord.Key(owner: owner, page: pageID)
    let before = try await rows.find(key)
    let content = applying(change, to: before?.content ?? "")
    guard content != before?.content ?? "" else { return content }
    try await rows.save(MemoryPageRecord(
      owner: owner, page: pageID, title: title, summary: summary, content: content,
      created: before?.created ?? change.at, updated: change.at))
    return content
  }

  /// The list as it stands; empty when there is none.
  static func content(owner: String, rows: HarmonyRows) async throws -> String {
    try await rows.find(MemoryPageRecord.Key(owner: owner, page: pageID))?.content ?? ""
  }

  /// `content` without the settled entries and with the new ones at its end.
  /// Lines the person wrote around the entries stay.
  static func applying(_ change: Change, to content: String) -> String {
    var lines = content.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    for done in change.done.map(normalized) where done.count >= 4 {
      lines.removeAll { isEntry($0) && normalized($0).contains(done) }
    }
    let day = Date(timeIntervalSince1970: Double(change.at) / 1000)
      .formatted(.iso8601.year().month().day())
    for entry in change.add {
      let text = entry.split(whereSeparator: \.isNewline).joined(separator: " ")
        .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-•")))
        .prefix(longestEntry)
      let wanted = normalized(String(text))
      guard wanted.count >= 4, !lines.contains(where: { normalized($0).contains(wanted) }) else { continue }
      lines.append("- \(day): \(text)")
    }
    var extra = lines.count(where: isEntry) - mostEntries
    lines.removeAll { line in
      guard extra > 0, isEntry(line) else { return false }
      extra -= 1
      return true
    }
    return lines.joined(separator: "\n")
  }

  private static func isEntry(_ line: String) -> Bool { line.hasPrefix("- ") }

  /// An entry for comparing: without its mark, spaces at its ends and case.
  private static func normalized(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-•"))).lowercased()
  }
}

extension MemoryPageRecord {
  /// Whether it is the Chat Bot's ``BotWatchList``, which nobody deletes.
  public var isBotList: Bool { page == BotWatchList.pageID }
}
