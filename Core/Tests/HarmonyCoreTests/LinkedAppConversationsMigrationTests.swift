import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 25 gives `conversations` its optional `linkedApp` column and
/// keeps every row (docs/LINKED_APPS.md, Code review; docs/DATA.md, Database
/// migrations).
@Suite("Linked app conversations migration")
struct LinkedAppConversationsMigrationTests {
  @Test func conversationsGainTheLinkedAppColumnAndKeepTheirRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-linked-app-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let current = try HarmonyTable.conversations.schema
    let before = try TableSchema(
      name: current.name, columns: current.columns.filter { $0.name != "linkedApp" },
      primaryKey: current.primaryKey, indexes: current.indexes)
    let database = try Database(directory: directory)
    let table = try await database.tables().create(before)
    try await database.tables().insert(try Document([
      DocumentField("owner", .text("ada")), DocumentField("conversation", .text("c1")),
      DocumentField("title", .text("Work")), DocumentField("kind", .text("work")),
      DocumentField("runState", .text("idle")), DocumentField("unread", .bool(false)),
      DocumentField("created", .number(Number(Int64(1)))), DocumentField("updated", .number(Number(Int64(1)))),
    ]), into: table)
    try await database.close()

    let migrated = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
    let after = try #require(try await migrated.tables().table(named: current.name))
    #expect(after.schema == current)
    #expect(try await migrated.tables().query(Query(table: after)).count == 1)
    try await migrated.close()
    let status = try await HarmonyMigrations.migrator(dataDirectory: directory).status()
    #expect(status.applied.map(\.id).contains(25))
  }
}
