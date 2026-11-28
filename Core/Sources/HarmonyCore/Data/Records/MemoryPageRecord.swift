/// One row of the `memory_pages` table: detailed notes too long for the memory
/// document, grouped by topic. The document points at a page as `[[page]]`.
public struct MemoryPageRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The page id, a kebab-case slug.
  public var page: String
  public var title: String
  public var summary: String
  /// The page, as Markdown without its title.
  public var content: String
  public var created: Int64
  public var updated: Int64
  /// True for a work page, which only Work conversations are given; nil
  /// for a page of the main memory (docs/DATA.md, Work memory).
  public var work: Bool?

  public var id: String { page }

  /// Whether this is a work page.
  public var isWork: Bool { work == true }

  public init(
    owner: String, page: String, title: String, summary: String, content: String, created: Int64, updated: Int64,
    work: Bool? = nil
  ) {
    self.owner = owner
    self.page = page
    self.title = title
    self.summary = summary
    self.content = content
    self.created = created
    self.updated = updated
    self.work = work
  }
}
