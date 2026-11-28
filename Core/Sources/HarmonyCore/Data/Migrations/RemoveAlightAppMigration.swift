import KwiftDB

/// Migration 8: Alight, the Wasm App that showed pages, became Paper, a
/// native part of the Harmony app (docs/PAPER.md), so no account keeps the
/// `alight` App (docs/DATA.md, Database migrations).
///
/// Removes, in every account, what a person's removal of an App removes
/// (`harmony-app-remove`): its `apps` row, its kept versions, its hooks, the
/// timers it made and its runs not sent yet; and its `app_catalog` row, so
/// no account is offered it again. The pages stay as they are: a page's
/// `changedBy` keeps naming the App that last changed it. A database
/// without the App is left as it is.
struct RemoveAlightAppMigration: DatabaseMigration {
  let id = 8
  let name = "remove-alight-app"

  /// The id Alight had.
  static let app = "alight"

  /// Each table that names Apps, and the column naming the App there.
  static let tables: [(table: HarmonyTable, column: String)] = [
    (.apps, "app"), (.appVersions, "app"), (.appCatalog, "app"), (.pluginHooks, "app"), (.timers, "createdBy"),
    (.scheduledRuns, "app"),
  ]

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    var removed: [String] = []
    for (harmonyTable, column) in Self.tables {
      guard let table = try await catalog.table(named: harmonyTable.name) else { continue }
      let rows = try await Self.rows(naming: column, in: table, catalog)
      for row in rows {
        let key = try table.schema.primaryKey.map { name in
          guard let value = row[name] else {
            throw KwiftDBError.invalidRow("\(self.name): a \(harmonyTable.name) row has no \(name)")
          }
          return value
        }
        try await catalog.delete(table, primaryKey: key)
      }
      if !rows.isEmpty { removed.append("\(rows.count) \(harmonyTable.name)") }
    }
    log("\(name): removed \(removed.isEmpty ? "nothing" : removed.joined(separator: ", "))")
    return removed.isEmpty ? "no account had the alight App" : "removed the alight App: " + removed.joined(separator: ", ")
  }

  /// No table names the App any more.
  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    for (harmonyTable, column) in Self.tables {
      guard let table = try await catalog.table(named: harmonyTable.name) else { continue }
      let left = try await Self.rows(naming: column, in: table, catalog).count
      guard left == 0 else {
        throw KwiftDBError.invalidRow("\(name): \(left) \(harmonyTable.name) rows still name the alight App")
      }
    }
  }

  /// The rows of `table` whose `column` is the App.
  private static func rows(naming column: String, in table: Table, _ catalog: TableCatalog) async throws -> [Document] {
    try await catalog.query(Query(table: table)).filter { $0[column] == .text(app) }
  }
}
