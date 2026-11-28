import Foundation

/// AWS's HTML documentation, shortened to plain text for doc comments and
/// tool descriptions.
enum AWSDocumentation {
  /// The first paragraph of `html` as plain text, cut at a sentence end
  /// within `limit` characters; nil when there is none.
  static func summary(_ html: String?, limit: Int) -> String? {
    guard var text = html, !text.isEmpty else { return nil }
    if let end = text.range(of: "</p>"), text.distance(from: text.startIndex, to: end.lowerBound) > 40 {
      text = String(text[..<end.lowerBound])
    }
    text = text.replacing(#/<[^>]*>/#, with: " ")
    for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
      text = text.replacingOccurrences(of: entity, with: character)
    }
    text = text.replacing(#/\s+/#, with: " ").trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return nil }
    guard text.count > limit else { return text }
    let cut = String(text.prefix(limit))
    if let sentence = cut.range(of: ". ", options: .backwards), cut.distance(from: cut.startIndex, to: sentence.lowerBound) > limit / 3 {
      return String(cut[..<sentence.lowerBound]) + "."
    }
    return cut.trimmingCharacters(in: .whitespaces) + "…"
  }
}
