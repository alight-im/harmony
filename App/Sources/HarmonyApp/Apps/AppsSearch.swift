import Foundation

/// Matches plugins and skills against the Apps page's search field.
enum AppsSearch {
  /// The plugins whose name or tagline contains every word of `query`,
  /// ignoring case and accents; all of them when `query` is blank.
  static func filter(_ plugins: [Plugin], by query: String) -> [Plugin] {
    let words = words(of: query)
    guard !words.isEmpty else { return plugins }
    return plugins.filter { matches(words, in: "\($0.name) \($0.tagline) \($0.developer)") }
  }

  /// The skills whose name or summary contains every word of `query`.
  static func filter(_ skills: [Skill], by query: String) -> [Skill] {
    let words = words(of: query)
    guard !words.isEmpty else { return skills }
    return skills.filter { matches(words, in: "\($0.name) \($0.summary)") }
  }

  private static func words(of query: String) -> [String] {
    query.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  private static func matches(_ words: [String], in text: String) -> Bool {
    words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
  }
}
