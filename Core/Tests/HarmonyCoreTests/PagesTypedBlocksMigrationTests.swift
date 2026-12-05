import AlightPaperKit
import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 3 types the blocks of every page (docs/PAGES.md, Migration 3).
@Suite("Pages typed blocks migration")
struct PagesTypedBlocksMigrationTests {
  /// The `pages` schema from before migration 3.
  static var oldSchema: TableSchema {
    get throws {
      try TableSchema(
        name: "pages",
        columns: [
          Column(name: "owner", type: .text), Column(name: "page", type: .text),
          Column(name: "parent", type: .text, optional: true), Column(name: "title", type: .text),
          Column(name: "icon", type: .text, optional: true), Column(name: "section", type: .text, optional: true),
          Column(name: "blocks", type: .text), Column(name: "order", type: .number),
          Column(name: "project", type: .text, optional: true), Column(name: "created", type: .number),
          Column(name: "updated", type: .number),
        ],
        primaryKey: ["owner", "page"],
        indexes: [HarmonyColumns.byProject])
    }
  }

  static func row(_ page: String, _ blocks: String) throws -> Document {
    try Document([
      DocumentField("owner", .text("u")), DocumentField("page", .text(page)), DocumentField("title", .text("T \(page)")),
      DocumentField("blocks", .text(blocks)), DocumentField("order", .number(try Number("1.5"))),
      DocumentField("created", .number(Number(Int64(1)))), DocumentField("updated", .number(Number(Int64(2)))),
    ])
  }

  /// A migrator with migration 3 alone: migration 1 needs real tables to
  /// decide about legacy keys, which these small databases do not have.
  static func migrator(_ directory: URL) throws -> DatabaseMigrator {
    try DatabaseMigrator(
      directory: directory,
      checkpoints: directory.appending(path: HarmonyMigrations.checkpointsName, directoryHint: .isDirectory),
      migrations: [PagesTypedBlocksMigration()])
  }

  static func withOldDatabase(_ rows: [Document], _ body: (URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-pages-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("could not remove \(directory.path): \(error)") }
    }
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let table = try await catalog.create(try oldSchema)
    for row in rows { try await catalog.insert(row, into: table) }
    try await database.close()
    try await body(directory)
  }

  @Test func typedJSONV1AndEmptyBlocksBecomeTyped() async throws {
    let typedJSON = #"[{"id":"a","type":"todo","text":"Buy","checked":true},{"id":"b","type":"toggle","text":"More","open":false,"children":[{"id":"c","type":"text","text":"Inside"}]},{"id":"d","type":"divider","text":"x"}]"#
    let v1 = #"[{"type":"p","content":[{"text":"Hello "},{"text":"world"}]},{"type":"image"},{"type":"p","text":"Second"}]"#
    try await Self.withOldDatabase([try Self.row("typed", typedJSON), try Self.row("v1", v1), try Self.row("empty", "")]) { directory in
      let migrated = try await Self.migrator(directory).open { _ in }
      let read = try await migrated.runRecorded { run in try await HarmonyRows(run).all(PageRecord.self) }
      let pages: [PageRecord]
      switch read.outcome {
      case .success(let found): pages = found
      case .failure(let error): throw error
      }
      let byID = Dictionary(uniqueKeysWithValues: pages.map { ($0.page, $0) })
      #expect(byID["typed"]?.blocks == [
        PageBlock(id: "a", kind: .todo, text: "Buy", checked: .on),
        PageBlock(id: "b", kind: .toggle, text: "More", open: .off, children: [PageBlock(id: "c", kind: .text, text: "Inside")]),
        PageBlock(id: "d", kind: .divider),
      ])
      #expect(byID["typed"]?.legacyBlocks == nil)
      #expect(byID["v1"]?.blocks == [
        PageBlock(id: "v1-1", kind: .text, text: "Hello world"), PageBlock(id: "v1-2", kind: .text, text: "Second"),
      ])
      #expect(byID["v1"]?.legacyBlocks == v1)
      #expect(byID["empty"]?.blocks == [])
      #expect(pages.allSatisfy { $0.version == 1 && $0.order == 1.5 && $0.created == 1 })
      try await migrated.close()
      let status = try await Self.migrator(directory).status()
      #expect(status.applied.map(\.id) == [3])
    }
  }

  @Test func invalidJSONFailsAndLeavesTheDatabaseAsItWas() async throws {
    try await Self.withOldDatabase([try Self.row("good", "[]"), try Self.row("bad", "{not json")]) { directory in
      await #expect {
        _ = try await Self.migrator(directory).open { _ in }
      } throws: { error in
        "\(error)".contains("(u, bad)")
      }
      let database = try Database(directory: directory)
      let table = try #require(try await database.tables().table(named: "pages"))
      #expect(table.schema == (try Self.oldSchema))
      try await database.close()
    }
  }
}
