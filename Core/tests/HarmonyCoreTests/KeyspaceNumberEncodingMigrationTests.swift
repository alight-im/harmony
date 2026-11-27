import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 1 moves legacy-encoded keys to their specification position,
/// and refuses, leaving the database as it was, when it cannot decide.
@Suite("Keyspace number-encoding migration")
struct KeyspaceNumberEncodingMigrationTests {
  /// A data directory with one table and one row, whose row key is returned.
  private func makeDatabase(at directory: URL) async throws -> [UInt8] {
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let notes = try await catalog.create(try TableSchema(
      name: "notes",
      columns: [Column(name: "owner", type: .text), Column(name: "note", type: .text), Column(name: "rank", type: .number)],
      primaryKey: ["owner", "note"]))
    try await catalog.insert(try Document([
      DocumentField("owner", .text("u")), DocumentField("note", .text("n1")), DocumentField("rank", .number(Number(Int64(7)))),
    ]), into: notes)
    let rows = try await database.scanKeys(from: [32, 116, 0, 1], to: [32, 116, 0, 2])
    try #require(rows.count == 1)
    try await database.close()
    return rows[0].key
  }

  /// Moves the row at `key` to where a legacy writer would have put it.
  private func writeLegacy(_ key: [UInt8], in directory: URL, keepingSpecificationValue keep: [UInt8]? = nil) async throws -> [UInt8] {
    let database = try Database(directory: directory)
    let value = try #require(try await database.readKey(key))
    let legacy = try KeyspaceKeyBytes.encode(KeyspaceKeyBytes.components(of: key), exponentShift: -1)
    var batch = WriteBatch()
    if let keep { batch.put(keep, for: key) } else { batch.delete(key) }
    batch.put(value, for: legacy)
    try await database.writeBatch(batch)
    try await database.close()
    return legacy
  }

  private func withDirectory(_ body: (URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-keyspace-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("could not remove \(directory.path): \(error)") }
    }
    try await body(directory)
  }

  @Test func legacyRowKeysMoveToTheirSpecificationPosition() async throws {
    try await withDirectory { directory in
      let key = try await makeDatabase(at: directory)
      let legacy = try await writeLegacy(key, in: directory)
      let database = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
      #expect(try await database.readKey(legacy) == nil)
      #expect(try await database.readKey(key) != nil)
      let row = try await database.tables().query(Query(table: try #require(try await database.tables().table(named: "notes"))))
      #expect(row.count == 1)
      try await database.close()
      let status = try await HarmonyMigrations.migrator(dataDirectory: directory).status()
      #expect(status.applied.map(\.id) == [1, 2])
      #expect(status.applied.first?.summary.hasPrefix("rewrote 1 legacy keys") == true)
    }
  }

  @Test func aConflictingTargetFailsAndRestores() async throws {
    try await withDirectory { directory in
      let key = try await makeDatabase(at: directory)
      let legacy = try await writeLegacy(key, in: directory, keepingSpecificationValue: Array("different".utf8))
      await #expect {
        _ = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
      } throws: { error in
        guard case MigrationError.failed(let id, _, let reason, _) = error else { return false }
        return id == 1 && reason.contains("1 conflicting keys")
      }
      let database = try Database(directory: directory)
      #expect(try await database.readKey(legacy) != nil)
      #expect(try await database.readKey(key) == Array("different".utf8))
      try await database.close()
      #expect(try await HarmonyMigrations.migrator(dataDirectory: directory).status().applied.isEmpty)
    }
  }
}
