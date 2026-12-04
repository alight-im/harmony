import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// A conversation's scripts are found through an index (docs/DATA.md,
/// Database migrations).
@Suite("Tunnel calls by conversation")
struct TunnelCallConversationIndexTests {
  private static func call(_ id: String, conversation: String) throws -> Document {
    try Document([
      DocumentField("owner", .text("ada")), DocumentField("call", .text(id)), DocumentField("device", .text("mac")),
      DocumentField("conversation", .text(conversation)), DocumentField("input", .document(Document([]))),
      DocumentField("folder", .text("/work")), DocumentField("state", .text("done")),
      DocumentField("created", .number(Number(Int64(1)))), DocumentField("updated", .number(Number(Int64(1)))),
    ])
  }

  @Test func existingCallsGetTheIndexAndKeepTheirRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-calls-by-conversation-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let current = try HarmonyTable.tunnelCalls.schema
    #expect(current.indexes.contains { $0.columns == ["owner", "conversation"] })
    let before = try TableSchema(
      name: current.name, columns: current.columns, primaryKey: current.primaryKey,
      indexes: current.indexes.filter { $0.name != "by-conversation" })
    let rows = [
      try Self.call("one", conversation: "main"), try Self.call("two", conversation: "main"),
      try Self.call("three", conversation: "other"),
    ]
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let table = try await catalog.create(before)
    for row in rows { try await catalog.insert(row, into: table) }
    try await database.close()

    let migrated = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
    let after = try #require(try await migrated.tables().table(named: current.name))
    #expect(after.schema == current)
    let kept = try await migrated.tables().query(Query(table: after))
    #expect(kept.count == rows.count)
    #expect(rows.allSatisfy(kept.contains))
    try await migrated.close()
  }
}
