import Foundation
import HarmonyCore
import SwiftUI

/// How Paper names, draws and offers each kind of block (PAPER.md, Blocks).
extension PageBlockKind {
  /// The name in the block menu.
  var paperTitle: String {
    switch self {
    case .text: "Text"
    case .heading1: "Heading 1"
    case .heading2: "Heading 2"
    case .heading3: "Heading 3"
    case .heading4: "Heading 4"
    case .bulleted: "Bulleted list"
    case .numbered: "Numbered list"
    case .todo: "To-do list"
    case .toggle: "Toggle list"
    case .quote: "Quote"
    case .divider: "Divider"
    case .page: "Page"
    }
  }

  /// The symbol in the block menu.
  var paperSymbol: String {
    switch self {
    case .text: "textformat"
    case .heading1: "textformat.size.larger"
    case .heading2: "textformat.size"
    case .heading3: "textformat.size.smaller"
    case .heading4: "textformat.alt"
    case .bulleted: "list.bullet"
    case .numbered: "list.number"
    case .todo: "checklist"
    case .toggle: "chevron.right.circle"
    case .quote: "text.quote"
    case .divider: "minus"
    case .page: "doc.text"
    }
  }

  /// Other words the slash command finds it by.
  var paperKeywords: [String] {
    switch self {
    case .text: ["paragraph", "plain"]
    case .heading1: ["h1", "title"]
    case .heading2: ["h2", "subtitle"]
    case .heading3: ["h3"]
    case .heading4: ["h4"]
    case .bulleted: ["bullet", "ul", "list"]
    case .numbered: ["number", "ol", "list"]
    case .todo: ["todo", "check", "task", "checkbox"]
    case .toggle: ["toggle", "disclosure", "collapse"]
    case .quote: ["quote", "blockquote"]
    case .divider: ["divider", "line", "rule", "hr"]
    case .page: ["page", "subpage", "child"]
    }
  }

  /// Whether `query` (what follows a `/`) finds this kind.
  func paperMatches(_ query: String) -> Bool {
    guard !query.isEmpty else { return true }
    let folded = query.lowercased()
    return paperTitle.lowercased().contains(folded) || paperKeywords.contains { $0.hasPrefix(folded) }
  }

  /// The kinds the block menu offers, in its order.
  static let paperMenuOrder: [PageBlockKind] = [
    .text, .heading1, .heading2, .heading3, .heading4, .bulleted, .numbered, .todo, .toggle, .quote, .divider, .page,
  ]

  /// The text style a block of this kind is set in.
  var paperTextStyle: Font.TextStyle {
    switch self {
    case .heading1: .title
    case .heading2: .title2
    case .heading3: .title3
    case .heading4: .headline
    default: .body
    }
  }

  /// Whether its text is bold.
  var paperIsBold: Bool {
    switch self {
    case .heading1, .heading2, .heading3, .heading4: true
    default: false
    }
  }
}
