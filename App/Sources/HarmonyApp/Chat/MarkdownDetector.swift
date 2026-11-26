import Foundation

/// Whether text is worth rendering as Markdown: headings, lists, emphasis,
/// links, quotes, tables or code fences.
enum MarkdownDetector {
  static func looksLikeMarkdown(_ text: String) -> Bool {
    if text.contains("**") || text.contains("```") || text.contains("](") { return true }
    let marks = text.split(separator: "\n").prefix(400).filter { line in
      let trimmed = line.drop { $0 == " " }
      return trimmed.hasPrefix("#") || trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ")
        || trimmed.hasPrefix("> ") || trimmed.hasPrefix("|")
        || trimmed.prefix(4).contains(". ") && trimmed.first?.isNumber == true
    }
    return marks.count >= 2
  }
}
