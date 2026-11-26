import HarmonyCore
import SwiftUI

/// One search result: its kind's symbol, the title, and one line of detail
/// (the matching text with the searched words in bold, or when it changed).
struct SearchResultRow: View {
  let result: SearchResult
  /// The searched words, folded, to set in bold in the detail.
  var words: [String] = []

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: result.systemImage)
        .font(.title3)
        .foregroundStyle(.secondary)
        .frame(width: 28)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(result.title)
          .font(.body)
          .lineLimit(1)
        Text(highlighted(result.detail))
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 2)
    .contentShape(Rectangle())
  }

  /// `text` with every searched word, wherever it occurs, in bold.
  private func highlighted(_ text: String) -> AttributedString {
    var attributed = AttributedString(text)
    let folded = SearchTerms.fold(text)
    // Folding keeps one character per character, so ranges line up.
    guard folded.count == text.count else { return attributed }
    for word in words where !word.isEmpty {
      var start = folded.startIndex
      while let range = folded.range(of: word, range: start..<folded.endIndex) {
        let lower = folded.distance(from: folded.startIndex, to: range.lowerBound)
        let upper = folded.distance(from: folded.startIndex, to: range.upperBound)
        let from = attributed.index(attributed.startIndex, offsetByCharacters: lower)
        let to = attributed.index(attributed.startIndex, offsetByCharacters: upper)
        attributed[from..<to].font = .subheadline.bold()
        attributed[from..<to].foregroundColor = .primary
        start = range.upperBound
      }
    }
    return attributed
  }
}
