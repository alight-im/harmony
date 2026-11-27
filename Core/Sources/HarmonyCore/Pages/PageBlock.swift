/// One block of a page's content, as Harmony stores it (docs/PAGES.md, The
/// typed form).
///
/// Stored in `pages.blocks` as a KwiftDB document; nil optionals are left out.
public struct PageBlock: Codable, Sendable, Equatable, Identifiable {
  /// Unique within the page, nested blocks included.
  public var id: String
  public var kind: PageBlockKind
  /// Markdown limited to inline styles; for a ``PageBlockKind/page`` block,
  /// the linked page's id; empty for a divider.
  public var text: String
  /// Whether a to-do item is done; only on ``PageBlockKind/todo``.
  public var checked: Bool?
  /// Whether a toggle shows its children; only on ``PageBlockKind/toggle``.
  public var open: Bool?
  /// Nested blocks; only on kinds that ``PageBlockKind/holdsChildren``.
  public var children: [PageBlock]?

  public init(
    id: String, kind: PageBlockKind, text: String = "", checked: Bool? = nil, open: Bool? = nil,
    children: [PageBlock]? = nil
  ) {
    self.id = id
    self.kind = kind
    self.text = text
    self.checked = checked
    self.open = open
    self.children = children
  }
}
