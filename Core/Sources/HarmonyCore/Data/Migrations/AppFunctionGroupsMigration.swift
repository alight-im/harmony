import KwiftDB

/// Migration 13: an App with groups (AWS: thousands of functions) no longer
/// sends every function to every device in its details. In place, each
/// stored `app_catalog` and `app_versions` row of an App with groups keeps
/// only its ungrouped functions and its groups' counts; every function moves
/// to `app_functions`, keyed by App, version and function, where devices
/// read a group's page at a time (docs/DATA.md, App functions).
struct AppFunctionGroupsMigration: DatabaseMigration {
  let id = 13
  let name = "app-function-groups"

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    let functions: Table
    if let existing = try await catalog.table(named: HarmonyTable.appFunctions.name) {
      functions = existing
    } else {
      functions = try await catalog.create(try HarmonyColumns.appFunctions)
    }
    var filled: Set<String> = []
    var shrunk = 0
    var moved = 0
    for type in [AppCatalogRecord.self as any PublishedAppRow.Type, AppVersionRecord.self] {
      guard let table = try await catalog.table(named: type.table.name) else { continue }
      for row in try await catalog.query(Query(table: table)) {
        var record = try type.decode(row)
        guard let groups = record.details.groups, !groups.isEmpty, record.details.functionCount == nil else { continue }
        let all = record.details.functions
        // One version's functions are the same in every account's row.
        if filled.insert("\(record.app) \(record.version)").inserted {
          for (order, function) in all.enumerated() {
            try await catalog.replace(
              Document(encoding: AppFunctionRecord(app: record.app, version: record.version, function: function, order: order)),
              in: functions)
            moved += 1
          }
        }
        record.details = record.details.listing(of: all)
        try await catalog.replace(record.document(), in: table)
        shrunk += 1
      }
    }
    log("\(name): \(shrunk) App rows keep only their ungrouped functions; \(moved) functions in app_functions")
    return "\(shrunk) App rows shrunk; \(moved) functions in app_functions"
  }

  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    for type in [AppCatalogRecord.self as any PublishedAppRow.Type, AppVersionRecord.self] {
      guard let table = try await catalog.table(named: type.table.name) else { continue }
      for row in try await catalog.query(Query(table: table)) {
        let record = try type.decode(row)
        guard let groups = record.details.groups, !groups.isEmpty else { continue }
        guard record.details.functionCount != nil, record.details.functions.allSatisfy({ $0.group == nil }) else {
          throw KwiftDBError.invalidRow("\(name): \(record.app) \(record.version) still lists its groups' functions")
        }
      }
    }
  }
}

extension PublishedAppRow {
  /// The row a stored App version is, decoded.
  static func decode(_ row: Document) throws -> Self {
    try ValueDecoder().decode(Self.self, from: .document(row))
  }

  /// The version as a stored row.
  func document() throws -> Document { try Document(encoding: self) }
}
