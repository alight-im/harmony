import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 6 gives `conversations` its optional `upgrade` column and keeps
/// every row (docs/DATA.md, Database migrations).
@Suite("Conversation work-upgrades migration")
struct ConversationWorkUpgradesMigrationTests {
  @Test func conversationsGainTheUpgradeColumnAndKeepTheirRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-work-upgrades-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let current = try HarmonyTable.conversations.schema
    let before = try TableSchema(
      name: current.name, columns: current.columns.filter { $0.name != "upgrade" },
      primaryKey: current.primaryKey, indexes: current.indexes)
    let database = try Database(directory: directory)
    let table = try await database.tables().create(before)
    try await database.tables().insert(try Document([
      DocumentField("owner", .text("ada")), DocumentField("conversation", .text("c1")),
      DocumentField("title", .text("Chat")), DocumentField("kind", .text("chat")),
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
    let upgrades = status.applied.first { $0.id == 6 }
    #expect(upgrades?.summary == "added upgrade to 1 conversations rows")
    // Migration 7 (code review sessions) finds the table already current:
    // migration 6 remade it with the whole current schema.
    #expect(status.applied.first { $0.id == 7 }?.summary == "conversations already current")
  }
}
