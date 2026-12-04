import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 26 gives `preferences`, `conversations` and `tunnel_devices`
/// their optional mount columns (docs/DATA.md, Database migrations).
@Suite("Workspace mounts migration")
struct WorkspaceMountsMigrationTests {
  private static let added: [(HarmonyTable, Set<String>)] = [
    (.preferences, ["workPlace", "subagentMounts"]), (.conversations, ["mount"]),
    (.tunnelDevices, ["mounts", "keptMounts"]),
  ]

  @Test func existingTablesGetTheColumnsAndKeepTheirRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-mount-columns-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let row = try Document([
      DocumentField("owner", .text("ada")), DocumentField("device", .text("mac")),
      DocumentField("name", .text("Mac")), DocumentField("platform", .text(TunnelPlatform.macOS.rawValue)),
      DocumentField("keyHash", .text("key")), DocumentField("created", .number(Number(Int64(1)))),
    ])
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    for (table, columns) in Self.added {
      let current = try table.schema
      #expect(columns.isSubset(of: Set(current.columns.map(\.name))))
      let before = try TableSchema(
        name: current.name, columns: current.columns.filter { !columns.contains($0.name) },
        primaryKey: current.primaryKey, indexes: current.indexes)
      let created = try await catalog.create(before)
      if table == .tunnelDevices { try await catalog.insert(row, into: created) }
    }
    // Applied on its own: in a database this old, the earlier migrations
    // are already in the ledger and do not run again.
    let migration = try #require(HarmonyMigrations.all.first { $0.id == 26 })
    #expect(migration.name == "workspace-mounts")
    _ = try await migration.apply(to: database) { _ in }
    try await migration.verify(database)

    for (table, _) in Self.added {
      let after = try #require(try await database.tables().table(named: table.name))
      #expect(after.schema == (try table.schema))
    }
    let devices = try #require(try await database.tables().table(named: HarmonyTable.tunnelDevices.name))
    #expect(try await database.tables().query(Query(table: devices)) == [row])
    try await database.close()
  }
}
