/// One row of the `pages` table: one of the account's documents, which
/// Harmony owns and Alight shows (docs/PAGES.md, The typed form).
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
  /// The page's content, typed (docs/PAGES.md).
  public var blocks: [PageBlock]
  /// Position among siblings, ascending.
  public var order: Double
  /// The project the page belongs to, or nil.
  public var project: String?
  /// 1 when created, one more on every change.
  public var version: Int64
  /// The App whose plugin made the last change; nil when the person or
  /// Harmony's own agent made it.
  public var changedBy: String?
  /// The V1 editor JSON the page carried before migration 3, kept until its
  /// blocks next change; nil otherwise.
  public var legacyBlocks: String?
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
    blocks: [PageBlock] = [],
    order: Double = 0,
    project: String? = nil,
    version: Int64 = 1,
    changedBy: String? = nil,
    legacyBlocks: String? = nil,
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
    self.version = version
    self.changedBy = changedBy
    self.legacyBlocks = legacyBlocks
    self.created = created
    self.updated = updated
  }
}
