import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 27 gives `bots` its optional `computer` column (docs/DATA.md,
/// Database migrations).
@Suite("Bot computer migration")
struct BotComputerMigrationTests {
  @Test func existingBotsGetTheColumnAndKeepTheirRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-bot-computer-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let row = try Document([
      DocumentField("owner", .text("ada")), DocumentField("bot", .text("chat")), DocumentField("kind", .text("chat")),
      DocumentField("name", .text("Dot")), DocumentField("instructions", .text("")),
      DocumentField("enabled", .bool(true)), DocumentField("created", .number(Number(Int64(1)))),
      DocumentField("updated", .number(Number(Int64(1)))),
    ])
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let current = try HarmonyTable.bots.schema
    let before = try TableSchema(
      name: current.name, columns: current.columns.filter { $0.name != "computer" },
      primaryKey: current.primaryKey, indexes: current.indexes)
    #expect(before.columns.count == current.columns.count - 1)
    try await catalog.insert(row, into: try await catalog.create(before))
    // Applied on its own, as for migration 26.
    let migration = try #require(HarmonyMigrations.all.first { $0.id == 27 })
    #expect(migration.name == "bot-computer")
    _ = try await migration.apply(to: database) { _ in }
    try await migration.verify(database)

    let after = try #require(try await database.tables().table(named: current.name))
    #expect(after.schema == current)
    #expect(try await database.tables().query(Query(table: after)) == [row])
    try await database.close()
  }
}
