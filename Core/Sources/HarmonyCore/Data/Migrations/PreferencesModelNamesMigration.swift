import KwiftDB

/// Migration 2: renames two `preferences` columns to say what they are
/// (docs/DATA.md, Database migrations): `titleFallbackModel` becomes
/// `fallbackModel` and `memoryModel` becomes `backgroundModel`. The fallback
/// model stands in for every background job, not only titles, and the
/// background model does more than memory.
///
/// The table is remade with the current schema and every row is carried
/// across with the two fields renamed and nothing else changed. A database
/// without `preferences`, or whose table already has the new columns, is
/// left as it is.
struct PreferencesModelNamesMigration: DatabaseMigration {
  let id = 2
  let name = "preferences-model-names"

  /// Old column name to new.
  static let renames = ["titleFallbackModel": "fallbackModel", "memoryModel": "backgroundModel"]

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    guard let existing = try await catalog.table(named: HarmonyTable.preferences.name) else {
      return "no preferences table"
    }
    let names = Set(existing.schema.columns.map(\.name))
    guard names.contains(where: { Self.renames[$0] != nil }) else { return "preferences already uses the new names" }

    let rows = try await catalog.query(Query(table: existing))
    try await catalog.drop(existing)
    let replacement = try await catalog.create(try HarmonyColumns.preferences)
    for row in rows {
      let fields = row.fields.map { field in DocumentField(Self.renames[field.name] ?? field.name, field.value) }
      try await catalog.insert(try Document(fields), into: replacement)
    }
    log("preferences-model-names: carried \(rows.count) rows across")
    return "renamed titleFallbackModel and memoryModel in \(rows.count) preferences rows"
  }

  /// The table has the current schema and no row keeps an old name.
  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    guard let table = try await catalog.table(named: HarmonyTable.preferences.name) else { return }
    guard table.schema == (try HarmonyColumns.preferences) else {
      throw KwiftDBError.invalidSchema("preferences does not have the current schema after the rename")
    }
    for row in try await catalog.query(Query(table: table)) where row.fields.contains(where: { Self.renames[$0.name] != nil }) {
      throw KwiftDBError.invalidRow("a preferences row still has an old model field name")
    }
  }
}
