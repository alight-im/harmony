import KwiftDB

/// Upgrades a database made before projects replaced workspaces
/// (docs/DATA.md, Upgrading a database with workspaces).
///
/// Runs inside `HarmonySchema.install`, before the tables are checked, and
/// does nothing on a database without a `workspaces` table, so it is safe to
/// run on every start.
enum ProjectsUpgrade {
  /// The tables projects replaced.
  static let obsolete = ["workspaces", "workspace_states", "workspace_routes"]

  static func run(on catalog: TableCatalog) async throws {
    guard let workspaces = try await catalog.table(named: "workspaces") else { return }
    let projects: Table
    if let existing = try await catalog.table(named: HarmonyTable.projects.name) {
      projects = existing
    } else {
      projects = try await catalog.create(try HarmonyColumns.projects)
    }
    var projectKeys = Set<ProjectKey>()
    for row in try await catalog.query(Query(table: workspaces)) where row["kind"] == .text("project") {
      guard let key = ProjectKey(row) else { continue }
      projectKeys.insert(key)
      try await catalog.replace(try project(from: row, key: key), in: projects)
    }
    try await rebuild(.conversations, on: catalog, projects: projectKeys)
    try await rebuild(.pages, on: catalog, projects: projectKeys)
    try await rebuild(.files, on: catalog, projects: [])
    for name in obsolete {
      if let table = try await catalog.table(named: name) { try await catalog.drop(table) }
    }
  }

  /// The `projects` row of a project workspace: `goal`, else `summary`, is
  /// the description; an archived workspace is archived as of its `updated`.
  private static func project(from row: Document, key: ProjectKey) throws -> Document {
    var fields = [DocumentField("owner", .text(key.owner)), DocumentField("project", .text(key.workspace))]
    fields.append(DocumentField("title", row["title"] ?? .text("Project")))
    if let description = [row["goal"], row["summary"]].compactMap({ $0 }).first(where: { $0 != .text("") }) {
      fields.append(DocumentField("description", description))
    }
    if row["status"] == .text("archived"), let updated = row["updated"] {
      fields.append(DocumentField("archived", updated))
    }
    for name in ["created", "updated"] {
      if let value = row[name] { fields.append(DocumentField(name, value)) }
    }
    return try Document(fields)
  }

  /// Remakes `table` with its current schema when it still has a `workspace`
  /// column: the column goes, and a row of a project workspace names that
  /// project.
  private static func rebuild(_ table: HarmonyTable, on catalog: TableCatalog, projects: Set<ProjectKey>) async throws {
    guard let existing = try await catalog.table(named: table.name),
      existing.schema.columns.contains(where: { $0.name == "workspace" })
    else { return }
    let rows = try await catalog.query(Query(table: existing))
    try await catalog.drop(existing)
    let replacement = try await catalog.create(try table.schema)
    for row in rows {
      var fields = row.fields.filter { $0.name != "workspace" }
      if let key = ProjectKey(row), projects.contains(key) {
        fields.append(DocumentField("project", .text(key.workspace)))
      }
      try await catalog.insert(try Document(fields), into: replacement)
    }
  }

  /// A workspace named by its owner and id, read from a row's text fields.
  struct ProjectKey: Hashable {
    var owner: String
    var workspace: String

    init?(_ row: Document) {
      guard case .text(let owner)? = row["owner"], case .text(let workspace)? = row["workspace"] else { return nil }
      self.owner = owner
      self.workspace = workspace
    }
  }
}
