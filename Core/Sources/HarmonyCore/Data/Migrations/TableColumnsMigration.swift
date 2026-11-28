import KwiftDB

/// A migration that gives existing tables the optional columns their current
/// schema adds (docs/DATA.md, Database migrations).
///
/// Each named table is remade with the current schema and every row is
/// carried across unchanged: the new columns are optional, so a row without
/// them is already valid. A table the database does not have, or that
/// already has the current schema, is left as it is.
struct TableColumnsMigration: DatabaseMigration {
  let id: Int
  let name: String
  /// The tables whose current schema adds optional columns.
  let tables: [HarmonyTable]

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    var summary: [String] = []
    for table in tables {
      let current = try table.schema
      guard let existing = try await catalog.table(named: table.name) else {
        summary.append("no \(table.name) table")
        continue
      }
      guard existing.schema != current else {
        summary.append("\(table.name) already current")
        continue
      }
      let added = Set(current.columns.map(\.name)).subtracting(existing.schema.columns.map(\.name))
      guard current.columns.filter({ added.contains($0.name) }).allSatisfy(\.optional),
        Set(existing.schema.columns.map(\.name)).isSubset(of: current.columns.map(\.name))
      else {
        throw KwiftDBError.invalidSchema("\(name): \(table.name) changes more than optional columns")
      }
      let rows = try await catalog.query(Query(table: existing))
      try await catalog.drop(existing)
      let replacement = try await catalog.create(current)
      for row in rows { try await catalog.insert(row, into: replacement) }
      log("\(name): carried \(rows.count) \(table.name) rows across")
      summary.append("added \(added.sorted().joined(separator: ", ")) to \(rows.count) \(table.name) rows")
    }
    return summary.joined(separator: "; ")
  }

  /// Every named table that exists has the current schema.
  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    for table in tables {
      guard let existing = try await catalog.table(named: table.name) else { continue }
      guard existing.schema == (try table.schema) else {
        throw KwiftDBError.invalidSchema("\(table.name) does not have the current schema after \(name)")
      }
    }
  }
}
