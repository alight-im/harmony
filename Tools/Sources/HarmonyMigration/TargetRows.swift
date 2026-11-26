import HarmonyCore
import KwiftDB

/// Typed row access to the V2 database the migration writes and verifies.
actor TargetRows {
  private let catalog: TableCatalog
  private var tables: [String: Table] = [:]

  init(database: Database) async {
    catalog = await database.tables()
  }

  /// Creates Harmony's tables, or checks that they match.
  func install() async throws {
    try await HarmonySchema.install(into: catalog)
  }

  /// Inserts the row, or replaces the row with the same primary key.
  func save<Record: HarmonyRecord>(_ record: Record) async throws {
    try await catalog.replace(try Document(encoding: record), in: try await table(Record.table))
  }

  /// The row with this primary key, or nil.
  func find<Key: HarmonyKey>(_ key: Key) async throws -> Key.Record? {
    let table = try await table(Key.Record.table)
    let conditions = zip(table.schema.primaryKey, key.values).map { Condition.equals($0, $1) }
    let rows = try await catalog.query(Query(table: table, conditions: conditions, limit: 1))
    return try rows.first.map { try $0.decode(Key.Record.self) }
  }

  /// How many rows `table` has, among those matching `conditions`.
  func count(_ table: HarmonyTable, where conditions: [Condition] = []) async throws -> Int {
    try await catalog.query(Query(table: try await self.table(table), conditions: conditions, columns: [table.schema.primaryKey[0]])).count
  }

  /// The values of one column of the rows matching `conditions`.
  func values(of column: String, in table: HarmonyTable, where conditions: [Condition] = []) async throws -> [Value] {
    let rows = try await catalog.query(Query(table: try await self.table(table), conditions: conditions, columns: [column]))
    return rows.compactMap { $0[column] }
  }

  private func table(_ table: HarmonyTable) async throws -> Table {
    if let cached = tables[table.name] { return cached }
    guard let found = try await catalog.table(named: table.name) else {
      throw MigrationError.missingTable(table.name)
    }
    tables[table.name] = found
    return found
  }
}
