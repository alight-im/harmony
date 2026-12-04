import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// A conversation's sub-agents are found through an index (docs/DATA.md,
/// Database migrations).
@Suite("Conversations by parent")
struct ConversationParentIndexTests {
  private static func conversation(_ id: String, parent: String?) throws -> Document {
    var fields = [
      DocumentField("owner", .text("ada")), DocumentField("conversation", .text(id)),
      DocumentField("title", .text(id)), DocumentField("kind", .text(ConversationKind.chat.rawValue)),
      DocumentField("runState", .text("idle")), DocumentField("unread", .bool(false)),
      DocumentField("created", .number(Number(Int64(1)))), DocumentField("updated", .number(Number(Int64(1)))),
    ]
    if let parent { fields.append(DocumentField("parent", .text(parent))) }
    return try Document(fields)
  }

  @Test func existingConversationsGetTheIndexAndKeepTheirRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-by-parent-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let current = try HarmonyTable.conversations.schema
    #expect(current.indexes.contains { $0.columns == ["owner", "parent"] })
    let before = try TableSchema(
      name: current.name, columns: current.columns, primaryKey: current.primaryKey,
      indexes: current.indexes.filter { $0.name != "by-parent" })
    let rows = [
      try Self.conversation("main", parent: nil), try Self.conversation("agent", parent: "main"),
      try Self.conversation("other", parent: nil), try Self.conversation("other-agent", parent: "other"),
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
