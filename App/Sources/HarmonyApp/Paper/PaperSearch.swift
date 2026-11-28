import Foundation
import HarmonyCore

/// One page that matches a search, and where (PAPER.md, Search).
struct PaperSearchResult: Identifiable, Sendable {
  var page: PageRecord
  /// The first block whose text matches, for a match in the content.
  var block: String?
  /// That block's text, as shown.
  var snippet: String?

  var id: String { page.page }
  var matchesTitle: Bool { block == nil }
}

/// Full-text search over the pages' titles and blocks.
enum PaperSearch {
  /// The pages where every word of `query` is in the title or in the
  /// blocks' text, case and diacritics ignored: title matches first, then
  /// content matches, each newest edit first.
  @concurrent
  static func results(for query: String, in pages: [PageRecord]) async -> [PaperSearchResult] {
    let words = query.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
    guard !words.isEmpty else { return [] }
    var titled: [PaperSearchResult] = []
    var content: [PaperSearchResult] = []
    for page in pages.sorted(by: { $0.updated > $1.updated }) {
      let title = fold(page.title)
      let blocks = flattened(page.blocks)
      let texts = blocks.map { (id: $0.id, text: PaperInlineMarkdown.plainText($0.text)) }
      let everything = ([title] + texts.map { fold($0.text) }).joined(separator: "\n")
      guard words.allSatisfy(everything.contains) else { continue }
      if words.allSatisfy(title.contains) {
        titled.append(PaperSearchResult(page: page))
      } else {
        let hit = texts.first { text in words.contains { fold(text.text).contains($0) } }
        content.append(PaperSearchResult(page: page, block: hit?.id, snippet: hit?.text))
      }
    }
    return titled + content
  }

  /// The words of `query` as search compares them, for highlighting.
  static func words(of query: String) -> [String] {
    query.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  private static func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
  }

  private static func flattened(_ blocks: [PageBlock]) -> [PageBlock] {
    blocks.flatMap { [$0] + flattened($0.children ?? []) }.filter { $0.kind != .page && $0.kind != .divider }
  }
}
