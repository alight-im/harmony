import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// A database from before code reviews gets the optional `review` column of
/// `conversations` and keeps every row (docs/REVIEW.md, Review sessions;
/// docs/DATA.md, Database migrations). Migration 6 remakes the table with
/// today's columns, so migration 7 finds the column there.
@Suite("Code review sessions migration")
struct CodeReviewSessionsMigrationTests {
  @Test func conversationsGainTheReviewColumnAndKeepTheirRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-review-sessions-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let current = try HarmonyTable.conversations.schema
    let before = try TableSchema(
      name: current.name, columns: current.columns.filter { $0.name != "review" && $0.name != "upgrade" },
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
    let rows = try await migrated.tables().query(Query(table: after))
    #expect(rows.count == 1)
    #expect(rows.first?["conversation"] == .text("c1"))
    #expect(rows.first?["title"] == .text("Work"))
    try await migrated.close()
    let status = try await HarmonyMigrations.migrator(dataDirectory: directory).status()
    #expect(status.applied.map(\.id).contains(7))
    #expect(status.applied.first { $0.id == 6 }?.summary.hasPrefix("remade 1 conversations rows") == true)
  }
}
