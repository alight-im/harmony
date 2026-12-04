import Foundation
import KwiftDB

/// Runs a message search over the index (docs/DATA.md, Search).
///
/// It reads only the newest `perTerm` index rows of each word, and then the
/// few messages that have every word, so a search costs the same however
/// many messages the account has, and syncs only those rows to the device.
enum MessageSearch {
  /// Index rows read for each word, newest first.
  static let perTerm = 400
  /// Most messages answered.
  static let limit = 30
  /// A last word this short is looked up whole, not as the start of a word:
  /// two letters start too many.
  static let shortestPrefix = 3

  static func run(_ query: MessageSearchQuery, owner: String, rows: HarmonyRows) async throws -> MessageSearchResults {
    let words = SearchTerms.terms(in: query.text)
    guard !words.isEmpty else { return MessageSearchResults(hits: []) }
    let phrases = quoted(in: query.text)
    let lastIsPrefix = query.text.last.map { !$0.isWhitespace && $0 != "\"" } ?? false

    // Each word's messages, newest first; the first word's order is kept.
    var order: [String] = []
    var places: [String: (conversation: String, message: String)] = [:]
    var matching: Set<String>?
    for (index, word) in words.enumerated() {
      let prefix = index == words.count - 1 && lastIsPrefix && word.count >= shortestPrefix
      let found = try await termRows(word, prefix: prefix, owner: owner, rows: rows)
      let ids = Set(found.map(\.message))
      if matching == nil {
        for row in found where places[row.message] == nil {
          order.append(row.message)
          places[row.message] = (row.conversation, row.message)
        }
      }
      matching = matching.map { $0.intersection(ids) } ?? ids
      if matching?.isEmpty == true { return MessageSearchResults(hits: []) }
    }

    var hits: [MessageSearchHit] = []
    var titles: [String: ConversationRecord?] = [:]
    for id in order where matching?.contains(id) == true {
      guard hits.count < limit, let place = places[id] else { break }
      guard let message = try await rows.find(
        MessageRecord.Key(owner: owner, conversation: place.conversation, message: place.message))
      else { continue }
      let folded = SearchTerms.fold(message.text)
      guard phrases.allSatisfy({ folded.contains($0) }) else { continue }
      if titles[place.conversation] == nil {
        titles[place.conversation] = try await rows.find(
          ConversationRecord.Key(owner: owner, conversation: place.conversation))
      }
      guard let conversation = titles[place.conversation] ?? nil, conversation.isListed else { continue }
      hits.append(MessageSearchHit(
        conversation: conversation.conversation, message: message.message, project: conversation.project,
        title: conversation.title, kind: conversation.kind,
        snippet: snippet(of: message.text, around: phrases.first ?? words[0]), created: message.created))
    }
    return MessageSearchResults(hits: hits)
  }

  /// The index rows of `word`, or of every term starting with it.
  private static func termRows(_ word: String, prefix: Bool, owner: String, rows: HarmonyRows) async throws
    -> [SearchTermRecord]
  {
    var conditions: [Condition] = [.equals("owner", owner)]
    if prefix {
      conditions.append(.compare(Comparison(column: "term", relation: .greaterOrEqual, value: .text(word))))
      conditions.append(.compare(Comparison(column: "term", relation: .less, value: .text(word + "\u{10FFFF}"))))
    } else {
      conditions.append(.equals("term", .text(word)))
    }
    // Read a bounded term page in primary-key order. Exact matches come
    // first, then completions. Rank only this page by message recency.
    let order = prefix ? [Order(column: "term"), Order(column: "position")] : [Order(column: "position")]
    let page = try await rows.all(SearchTermRecord.self, where: conditions, orderedBy: order, limit: perTerm)
    return prefix ? page.sorted { $0.position < $1.position } : page
  }

  /// The double-quoted parts of `text`, folded, for exact matching.
  static func quoted(in text: String) -> [String] {
    text.split(separator: "\"", omittingEmptySubsequences: false)
      .enumerated()
      .compactMap { index, part in
        let phrase = SearchTerms.words(in: String(part)).joined(separator: " ")
        return index % 2 == 1 && !phrase.isEmpty ? phrase : nil
      }
  }

  /// About 120 characters of `text` around the first place `needle` shows,
  /// ignoring case and accents, on one line.
  static func snippet(of text: String, around needle: String) -> String {
    let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
    guard let range = line.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) else {
      return String(line.prefix(120))
    }
    let start = line.index(range.lowerBound, offsetBy: -40, limitedBy: line.startIndex) ?? line.startIndex
    let end = line.index(start, offsetBy: 120, limitedBy: line.endIndex) ?? line.endIndex
    let cut = line[start..<end].trimmingCharacters(in: .whitespaces)
    return (start > line.startIndex ? "…" : "") + cut + (end < line.endIndex ? "…" : "")
  }
}
