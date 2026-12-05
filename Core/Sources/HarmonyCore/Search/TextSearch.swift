import Foundation

/// What someone typed in a search field, matched the forgiving way people
/// expect: word order does not matter, case and accents are ignored, and a
/// longer word may have one typo.
///
/// "client mi" finds "Minecraft client fu…": every typed word has to turn up
/// in one of the searched texts, wherever it sits. The apps and the server
/// match the same way, so a query that searches (such as `harmony-files`)
/// answers what the screen would have kept.
public struct TextSearch: Sendable {
  /// The typed words, folded for comparison.
  private let terms: [String]

  public init(_ text: String) {
    terms = text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
      .map { Self.fold(String($0)) }
  }

  /// Whether nothing was typed, so everything matches.
  public var isEmpty: Bool { terms.isEmpty }

  /// Whether every typed word turns up in `texts`.
  public func matches(_ texts: String?...) -> Bool {
    matches(texts)
  }

  /// Whether every typed word turns up in `texts`.
  public func matches(_ texts: [String?]) -> Bool {
    guard !terms.isEmpty else { return true }
    let folded = texts.compactMap { $0 }.map(Self.fold)
    let words = folded.flatMap { $0.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }) }.map(String.init)
    return terms.allSatisfy { term in
      folded.contains { $0.contains(term) } || (term.count >= 4 && words.contains { Self.isOneTypoAway(term, $0) })
    }
  }

  /// Folds without the device's locale, so every device and the server agree.
  private static func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }

  /// Whether `term` is `word`'s start, or the whole word, with one letter
  /// changed, added or left out.
  private static func isOneTypoAway(_ term: String, _ word: String) -> Bool {
    let term = Array(term)
    let candidates = Array(word)
    // Compare against the word's start of about the same length, so a typed
    // prefix with a typo still finds a longer word.
    for length in max(term.count - 1, 1)...(term.count + 1) where length <= candidates.count {
      if editDistance(term, candidates[..<length]) <= 1 { return true }
    }
    return false
  }

  private static func editDistance(_ a: [Character], _ b: ArraySlice<Character>) -> Int {
    let b = Array(b)
    var previous = Array(0...b.count)
    for (i, x) in a.enumerated() {
      var current = [i + 1]
      for (j, y) in b.enumerated() {
        current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (x == y ? 0 : 1)))
      }
      previous = current
    }
    return previous[b.count]
  }
}
