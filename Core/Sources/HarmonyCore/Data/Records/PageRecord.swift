/// One row of the `pages` table: an Alight page, one of the account's documents.
public struct PageRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The page id.
  public var page: String
  /// The page this one sits under, or nil at the top.
  public var parent: String?
  public var title: String
  public var icon: String?
  /// The group the page is listed under, or nil.
  public var section: String?
  /// The page's blocks, as the JSON array text the editor reads and writes.
  public var blocks: String
  /// Position among siblings, ascending.
  public var order: Double
  /// The project the page belongs to, or nil.
  public var project: String?
  public var created: Int64
  public var updated: Int64

  public var id: String { page }

  public init(
    owner: String,
    page: String,
    parent: String? = nil,
    title: String,
    icon: String? = nil,
    section: String? = nil,
    blocks: String = "[]",
    order: Double = 0,
    project: String? = nil,
    created: Int64,
    updated: Int64
  ) {
    self.owner = owner
    self.page = page
    self.parent = parent
    self.title = title
    self.icon = icon
    self.section = section
    self.blocks = blocks
    self.order = order
    self.project = project
    self.created = created
    self.updated = updated
  }
}
