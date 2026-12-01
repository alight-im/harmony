import Foundation
import HarmonyPluginWire

/// Reads and writes the inline-styled Markdown of an App's rich-text editor
/// (ALIGHT.md, Blocks): `**bold**`, `*italic*`, `<u>underline</u>`,
/// `~~strikethrough~~`, `` `code` ``, `[link](url)` and `$math$`.
///
/// The editor works on runs; a run is text with the set of styles and the
/// link that apply to all of it.
enum InlineMarkdownCodec {
  struct Run: Equatable {
    var text: String
    var styles: Set<PluginTextStyle>
    var link: String?
  }

  /// The runs of `markdown`. Unclosed markers are kept as text.
  static func runs(_ markdown: String) -> [Run] {
    var runs: [Run] = []
    var active: Set<PluginTextStyle> = []
    var text = ""
    var index = markdown.startIndex

    func flush() {
      guard !text.isEmpty else { return }
      runs.append(Run(text: text, styles: active, link: nil))
      text = ""
    }
    func toggle(_ style: PluginTextStyle, closingWith marker: String, after: String.Index) -> Bool {
      // Opening only when the marker closes later; closing when active.
      if active.contains(style) || markdown[after...].contains(marker) {
        flush()
        if active.contains(style) { active.remove(style) } else { active.insert(style) }
        return true
      }
      return false
    }

    while index < markdown.endIndex {
      let rest = markdown[index...]
      if active.contains(.code) || active.contains(.math) {
        let marker = active.contains(.code) ? "`" : "$"
        if rest.hasPrefix(marker) {
          flush()
          active.remove(active.contains(.code) ? .code : .math)
          index = markdown.index(after: index)
        } else {
          text.append(markdown[index])
          index = markdown.index(after: index)
        }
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
        var styles = active
        styles.insert(.link)
        runs.append(Run(text: link.text, styles: styles, link: link.url))
        index = link.end
      } else {
        text.append(markdown[index])
        index = markdown.index(after: index)
      }
    }
    flush()
    return runs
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

  /// The Markdown of `runs`.
  static func markdown(_ runs: [Run]) -> String {
    runs.map { run in
      if run.styles.contains(.code) { return "`\(run.text)`" }
      if run.styles.contains(.math) { return "$\(run.text)$" }
      var text = escaped(run.text)
      if run.styles.contains(.italic) { text = "*\(text)*" }
      if run.styles.contains(.bold) { text = "**\(text)**" }
      if run.styles.contains(.strikethrough) { text = "~~\(text)~~" }
      if run.styles.contains(.underline) { text = "<u>\(text)</u>" }
      if let link = run.link { text = "[\(text)](\(link))" }
      return text
    }.joined()
  }

  /// `text` with the characters that would start a style escaped.
  private static func escaped(_ text: String) -> String {
    var result = ""
    for character in text {
      if "*~`$[\\".contains(character) { result.append("\\") }
      result.append(character)
    }
    return result
  }
}
