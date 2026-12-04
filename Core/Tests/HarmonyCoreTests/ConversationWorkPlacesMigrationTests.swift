import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 6 gives `conversations` its `device` and `upgrade` columns, a
/// conversation with a folder its folder's computer, and a chat without one
/// the person's last Work place (docs/DATA.md, Database migrations).
@Suite("Conversation work-places migration")
struct ConversationWorkPlacesMigrationTests {
  private static func conversation(
    _ id: String, kind: ConversationKind, folder: String?, updated: Int64
  ) throws -> Document {
    var fields = [
      DocumentField("owner", .text("ada")), DocumentField("conversation", .text(id)),
      DocumentField("title", .text(id)), DocumentField("kind", .text(kind.rawValue)),
      DocumentField("runState", .text("idle")), DocumentField("unread", .bool(false)),
      DocumentField("created", .number(Number(Int64(1)))), DocumentField("updated", .number(Number(updated))),
    ]
    if let folder { fields.append(DocumentField("folder", .text(folder))) }
    return try Document(fields)
  }

  @Test func conversationsGetTheirComputerAndChatsTheLastWorkPlace() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-work-places-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let current = try HarmonyTable.conversations.schema
    let before = try TableSchema(
      name: current.name, columns: current.columns.filter { !["upgrade", "device"].contains($0.name) },
      primaryKey: current.primaryKey, indexes: current.indexes)
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let table = try await catalog.create(before)
    for row in [
      try Self.conversation("old-work", kind: .work, folder: "/work/old", updated: 2),
      try Self.conversation("new-work", kind: .work, folder: "/work/app", updated: 9),
      try Self.conversation("chat", kind: .chat, folder: nil, updated: 3),
    ] {
      try await catalog.insert(row, into: table)
    }
    let folders = try await catalog.create(try HarmonyTable.workFolders.schema)
    for (id, path) in [("f1", "/work/old"), ("f2", "/work/app")] {
      try await catalog.insert(try Document([
        DocumentField("owner", .text("ada")), DocumentField("folder", .text(id)),
        DocumentField("path", .text(path)), DocumentField("device", .text("mac")),
      ]), into: folders)
    }
    try await database.close()

    let migrated = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
    let after = try #require(try await migrated.tables().table(named: current.name))
    #expect(after.schema == current)
    let rows = try await migrated.tables().query(Query(table: after))
    let byID = Dictionary(uniqueKeysWithValues: rows.compactMap { row -> (String, Document)? in
      guard case .text(let id)? = row["conversation"] else { return nil }
      return (id, row)
    })
    #expect(byID["old-work"]?["device"] == .text("mac"))
    #expect(byID["chat"]?["folder"] == .text("/work/app"))
    #expect(byID["chat"]?["device"] == .text("mac"))
    try await migrated.close()
    let status = try await HarmonyMigrations.migrator(dataDirectory: directory).status()
    let summary = status.applied.first { $0.id == 6 }?.summary
    #expect(summary == "remade 3 conversations rows: 2 given their folder's computer, 1 chats given the last Work place")
    // Migration 7 (code review sessions) finds the table already current:
    // migration 6 remade it with the whole current schema.
    #expect(status.applied.first { $0.id == 7 }?.summary == "conversations already current")
  }
}
