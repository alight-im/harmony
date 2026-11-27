/// One block of a page, as an App's UI reads and writes it: the wire's copy
/// of Harmony's typed block (docs/PAGES.md, The typed form). The host checks
/// every page against Harmony's page rules when it saves one.
public struct PluginPageBlock: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  /// The block's kind, by its name in docs/PAGES.md: `text`, `heading1` …
  /// `heading4`, `bulleted`, `numbered`, `todo`, `toggle`, `quote`,
  /// `divider` or `page`.
  public var kind: String
  /// Inline Markdown; for a `page` block, the linked page's id.
  public var text: String
  /// Whether a `todo` is done.
  public var checked: Bool?
  /// Whether a `toggle` shows its children.
  public var open: Bool?
  /// Nested blocks of list items and toggles.
  public var children: [PluginPageBlock]?

  public init(
    id: String, kind: String, text: String = "", checked: Bool? = nil, open: Bool? = nil,
    children: [PluginPageBlock]? = nil
  ) {
    self.id = id
    self.kind = kind
    self.text = text
    self.checked = checked
    self.open = open
    self.children = children
  }
}
