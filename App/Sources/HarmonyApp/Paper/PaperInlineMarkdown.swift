import Foundation
import HarmonyCore

/// Reads and writes the inline-styled Markdown a block's `text` holds
/// (docs/PAGES.md, The typed form): `**bold**`, `*italic*`, `<u>underline</u>`,
/// `~~strikethrough~~`, `` `code` ``, `$math$` and `[link](url)`.
///
/// Paper's editor works on runs: a run is text with the styles and the link
/// that apply to all of it. Unclosed markers are kept as text, and the
/// characters that would open a style are escaped when written.
enum PaperInlineMarkdown {
  /// Text with the styles and the link that apply to all of it.
  struct Run: Equatable, Sendable {
    var text: String
    var styles: Set<PaperTextStyle>
    /// The link's target, for a run with ``PaperTextStyle/link``.
    var link: String?
  }

  /// The runs of `markdown`.
  static func runs(_ markdown: String) -> [Run] {
    var runs: [Run] = []
    var active: Set<PaperTextStyle> = []
    var text = ""
    var index = markdown.startIndex

    func flush() {
      guard !text.isEmpty else { return }
      runs.append(Run(text: text, styles: active, link: nil))
      text = ""
    }
    /// Opens `style` when its closing marker follows, or closes it when open.
    func toggle(_ style: PaperTextStyle, closingWith marker: String, after: String.Index) -> Bool {
      guard active.contains(style) || markdown[after...].contains(marker) else { return false }
      flush()
      if active.contains(style) { active.remove(style) } else { active.insert(style) }
      return true
    }

    while index < markdown.endIndex {
      let rest = markdown[index...]
      if let verbatim = active.first(where: \.isVerbatim) {
        let marker = verbatim == .code ? "`" : "$"
        if rest.hasPrefix(marker) {
          flush()
          active.remove(verbatim)
        } else {
          text.append(markdown[index])
        }
        index = markdown.index(after: index)
        continue
      }
      if rest.hasPrefix("\\"), let next = markdown.index(index, offsetBy: 1, limitedBy: markdown.endIndex),
        next < markdown.endIndex
      {
        text.append(markdown[next])
        index = markdown.index(after: next)
      } else if rest.hasPrefix("**"), toggle(.bold, closingWith: "**", after: markdown.index(index, offsetBy: 2)) {
        index = markdown.index(index, offsetBy: 2)
      } else if rest.hasPrefix("~~"), toggle(.strikethrough, closingWith: "~~", after: markdown.index(index, offsetBy: 2)) {
        index = markdown.index(index, offsetBy: 2)
      } else if rest.hasPrefix("<u>"), toggle(.underline, closingWith: "</u>", after: markdown.index(index, offsetBy: 3)) {
        index = markdown.index(index, offsetBy: 3)
      } else if rest.hasPrefix("</u>"), active.contains(.underline) {
        flush()
        active.remove(.underline)
        index = markdown.index(index, offsetBy: 4)
      } else if rest.hasPrefix("`"), toggle(.code, closingWith: "`", after: markdown.index(after: index)) {
        index = markdown.index(after: index)
      } else if rest.hasPrefix("$"), toggle(.math, closingWith: "$", after: markdown.index(after: index)) {
        index = markdown.index(after: index)
      } else if rest.hasPrefix("*"), toggle(.italic, closingWith: "*", after: markdown.index(after: index)) {
        index = markdown.index(after: index)
      } else if rest.hasPrefix("["), let link = Self.link(in: rest) {
        flush()
        // The link's own text may carry styles; they apply under the link.
        for inner in Self.runs(link.text) {
          runs.append(Run(text: inner.text, styles: inner.styles.union(active).union([.link]), link: link.url))
        }
        index = link.end
      } else {
        text.append(markdown[index])
        index = markdown.index(after: index)
      }
    }
    flush()
    return runs
  }

  /// The Markdown of `runs`.
  static func markdown(_ runs: [Run]) -> String {
    merged(runs).map { run in
      var text: String
      if run.styles.contains(.code) {
        text = "`\(run.text.replacingOccurrences(of: "`", with: "'"))`"
      } else if run.styles.contains(.math) {
        text = "$\(run.text.replacingOccurrences(of: "$", with: "＄"))$"
      } else {
        text = escaped(run.text)
        if run.styles.contains(.italic) { text = "*\(text)*" }
        if run.styles.contains(.bold) { text = "**\(text)**" }
      }
      if run.styles.contains(.strikethrough) { text = "~~\(text)~~" }
      if run.styles.contains(.underline) { text = "<u>\(text)</u>" }
      if run.styles.contains(.link), let link = run.link { text = "[\(text)](\(link))" }
      return text
    }.joined()
  }

  /// The text of `markdown` without its marks, as search reads it.
  static func plainText(_ markdown: String) -> String {
    runs(markdown).map(\.text).joined()
  }

  /// `runs` with neighbours of the same styles and link joined, and empty
  /// runs dropped, so the Markdown never holds `****`.
  private static func merged(_ runs: [Run]) -> [Run] {
    var result: [Run] = []
    for run in runs where !run.text.isEmpty {
      if let last = result.last, last.styles == run.styles, last.link == run.link {
        result[result.count - 1].text += run.text
      } else {
        result.append(run)
      }
    }
    return result
  }

  /// `[text](url)` at the start of `rest`, with where it ends.
  private static func link(in rest: Substring) -> (text: String, url: String, end: String.Index)? {
    guard let close = rest.firstIndex(of: "]"), rest[rest.index(after: close)...].hasPrefix("("),
      let end = rest[close...].firstIndex(of: ")")
    else { return nil }
    let text = String(rest[rest.index(after: rest.startIndex)..<close])
    let url = String(rest[rest.index(close, offsetBy: 2)..<end])
    return (text, url, rest.index(after: end))
  }

  /// `text` with the characters that would start a style escaped.
  private static func escaped(_ text: String) -> String {
    var result = ""
    for character in text {
      if "*~`$[\\<".contains(character) { result.append("\\") }
      result.append(character)
    }
    return result
  }
}
