import Foundation

/// How message text becomes search terms (docs/DATA.md, Search).
///
/// A term is a run of letters and digits, folded to lowercase without
/// accents, at least two characters long and cut at 32. Messages are indexed
/// by their terms; a query is split the same way, so case and accents never
/// matter.
public enum SearchTerms {
  /// The longest term kept; longer words are cut, as in the query.
  public static let maximumLength = 32

  /// The distinct terms of `text`, in first-seen order.
  public static func terms(in text: String) -> [String] {
    var seen = Set<String>()
    return words(in: text).filter { seen.insert($0).inserted }
  }

  /// The terms of `text` in order, repeats included, for phrase matching.
  public static func words(in text: String) -> [String] {
    fold(text)
      .split { !$0.isLetter && !$0.isNumber }
      .compactMap { word in
        word.count >= 2 ? String(word.prefix(maximumLength)) : nil
      }
  }

  /// `text` in lowercase without accents, as terms are compared.
  public static func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
  }
}
