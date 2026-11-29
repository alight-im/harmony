/// One row of the `projects` table.
///
/// A project holds no content of its own: conversations, artifacts and pages
/// name it through their `project` field (docs/DATA.md, Projects).
public struct ProjectRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The project id, a lowercase UUID the app made.
  public var project: String
  public var title: String
  /// What the project is about; the worker gives it to the model in the
  /// system prompt of the project's conversations. Nil when empty.
  public var description: String?
  /// When the project was archived, or nil.
  public var archived: Int64?
  /// When the project was pinned to the top of the Projects list, or nil.
  public var pinned: Int64?
  /// Milliseconds since 1970.
  public var created: Int64
  public var updated: Int64

  public var id: String { project }

  public init(
    owner: String,
    project: String,
    title: String,
    description: String? = nil,
    archived: Int64? = nil,
    pinned: Int64? = nil,
    created: Int64,
    updated: Int64
  ) {
    self.owner = owner
    self.project = project
    self.title = title
    self.description = description
    self.archived = archived
    self.pinned = pinned
    self.created = created
    self.updated = updated
  }
}
