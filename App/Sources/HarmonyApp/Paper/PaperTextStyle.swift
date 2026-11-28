import Foundation
import HarmonyCore
/// An inline style of a block's text (docs/PAGES.md, The typed form): what
/// Paper's formatting toolbar toggles on a selection.
enum PaperTextStyle: String, CaseIterable, Hashable, Sendable {
  case bold, italic, underline, strikethrough, code, math, link

  /// The style's name, for the toolbar's accessibility labels.
  var title: String {
    switch self {
    case .bold: "Bold"
    case .italic: "Italic"
    case .underline: "Underline"
    case .strikethrough: "Strikethrough"
    case .code: "Code"
    case .math: "Math"
    case .link: "Link"
    }
  }

  /// The style's symbol in the formatting toolbar.
  var systemImage: String {
    switch self {
    case .bold: "bold"
    case .italic: "italic"
    case .underline: "underline"
    case .strikethrough: "strikethrough"
    case .code: "chevron.left.forwardslash.chevron.right"
    case .math: "x.squareroot"
    case .link: "link"
    }
  }

  /// Whether the style sets the text in a monospaced face of its own, so
  /// no other style nests inside it in Markdown.
  var isVerbatim: Bool { self == .code || self == .math }
}
