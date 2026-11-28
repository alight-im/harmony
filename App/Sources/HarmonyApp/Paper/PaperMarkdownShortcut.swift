import Foundation
import HarmonyCore

/// The Markdown shortcuts that turn a text block into another kind when
/// typed at its start, followed by a space (PAPER.md, Editing).
enum PaperMarkdownShortcut {
  /// Each shortcut's typed prefix, space included, and the kind it makes;
  /// longer prefixes first, so `## ` is not read as `# `.
  static let prefixes: [(prefix: String, kind: PageBlockKind)] = [
    ("#### ", .heading4), ("### ", .heading3), ("## ", .heading2), ("# ", .heading1),
    ("- ", .bulleted), ("* ", .bulleted), ("1. ", .numbered), ("[] ", .todo), ("> ", .toggle), ("\" ", .quote),
  ]

  /// The kind `plain` (a text block's shown text) asks for, and how many
  /// characters its prefix takes, or nil when it starts with no shortcut.
  static func match(_ plain: String) -> (kind: PageBlockKind, length: Int)? {
    prefixes.first { plain.hasPrefix($0.prefix) }.map { ($0.kind, $0.prefix.count) }
  }

  /// Whether `plain` asks for a divider: exactly `---`.
  static func isDivider(_ plain: String) -> Bool { plain == "---" }

  /// `markdown` without its first `count` shown characters.
  static func dropping(_ count: Int, from markdown: String) -> String {
    var remaining = count
    var runs = PaperInlineMarkdown.runs(markdown)
    while remaining > 0, !runs.isEmpty {
      let take = min(remaining, runs[0].text.count)
      runs[0].text.removeFirst(take)
      remaining -= take
      if runs[0].text.isEmpty { runs.removeFirst() }
    }
    return PaperInlineMarkdown.markdown(runs)
  }
}
