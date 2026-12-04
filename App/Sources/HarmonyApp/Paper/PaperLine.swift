import Foundation
import HarmonyCore

/// One block of a page as Paper edits it: the block without its children,
/// at a depth in the page's outline (``PaperOutline``).
///
/// Editing a flat list of lines makes splitting, merging, moving, indenting
/// and selecting blocks list operations; the tree of ``PageBlock``s is
/// rebuilt from the depths when the page is saved.
struct PaperLine: Identifiable, Equatable, Sendable {
  /// The block's id, unique within the page.
  var id: String
  var kind: PageBlockKind
  /// Inline Markdown; a linked page's id for ``PageBlockKind/page``; empty
  /// for a divider.
  var text: String
  /// Whether a to-do is done; only on ``PageBlockKind/todo``.
  var checked: Bool?
  /// Whether a toggle shows its children; only on ``PageBlockKind/toggle``.
  var open: Bool?
  /// How deep the block nests: 0 at the top.
  var depth: Int

  init(
    id: String, kind: PageBlockKind, text: String = "", checked: Bool? = nil, open: Bool? = nil, depth: Int = 0
  ) {
    self.id = id
    self.kind = kind
    self.text = text
    self.checked = checked
    self.open = open
    self.depth = depth
  }

  /// Whether the block's text is edited in a text view.
  var media: PaperMedia? { kind == .text ? PaperMedia(markdown: text) : nil }
  var isTextual: Bool { kind != .divider && kind != .page && media == nil }

  /// This line turned into `kind`, keeping what the new kind uses
  /// (docs/PAGES.md, The typed form: `checked` only on to-dos, `open` only
  /// on toggles, no text on a divider).
  func turned(into kind: PageBlockKind) -> PaperLine {
    var line = self
    line.kind = kind
    line.checked = kind == .todo ? (checked ?? false) : nil
    line.open = kind == .toggle ? (open ?? true) : nil
    if kind == .divider || (self.kind == .page && kind != .page) { line.text = "" }
    return line
  }
}
