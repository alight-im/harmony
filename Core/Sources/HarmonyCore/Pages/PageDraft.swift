/// A page as an agent wrote it in the XML form, checked and ready to store
/// (docs/PAGES.md, Writing a page from XML).
///
/// `id`, `version` and `order` are what the XML gave, nil where it gave
/// nothing; the caller decides what they mean for a create or an update.
public struct PageDraft: Sendable, Equatable {
  /// The page's id, when the XML named one.
  public var id: String?
  /// The version the agent read, when the XML gave one.
  public var version: Int64?
  public var title: String
  public var icon: String?
  public var parent: String?
  public var order: Double?
  public var section: String?
  public var project: String?
  public var blocks: [PageBlock]

  public init(
    id: String? = nil, version: Int64? = nil, title: String, icon: String? = nil, parent: String? = nil,
    order: Double? = nil, section: String? = nil, project: String? = nil, blocks: [PageBlock] = []
  ) {
    self.id = id
    self.version = version
    self.title = title
    self.icon = icon
    self.parent = parent
    self.order = order
    self.section = section
    self.project = project
    self.blocks = blocks
  }
}
