import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 8 removes the `alight` App from every account (docs/DATA.md,
/// Database migrations) and leaves every other App as it was.
@Suite("Remove Alight App migration")
struct RemoveAlightAppMigrationTests {
  @Test func removesAlightRowsAndKeepsOtherApps() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(
      path: "harmony-remove-alight-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("could not remove \(directory.path): \(error)") }
    }
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let apps = try await catalog.create(try HarmonyTable.apps.schema)
    for app in ["alight", "cairn"] {
      let record = AppRecord(owner: "u", app: app, name: app, enabled: true, current: "26.11.3", builtIn: true, updated: 1)
      try await catalog.insert(try Document(encoding: record), into: apps)
    }
    try await database.close()

    let migrator = try DatabaseMigrator(
      directory: directory,
      checkpoints: directory.appending(path: HarmonyMigrations.checkpointsName, directoryHint: .isDirectory),
      migrations: [RemoveAlightAppMigration()])
    let migrated = try await migrator.open { _ in }
    let table = try #require(try await migrated.tables().table(named: HarmonyTable.apps.name))
    let left = try await migrated.tables().query(Query(table: table)).map { try $0.decode(AppRecord.self).app }
    #expect(left == ["cairn"])
    try await migrated.close()
  }
}
