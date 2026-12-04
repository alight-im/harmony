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
      #expect(status.applied.map(\.id) == HarmonyMigrations.all.map(\.id))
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

  /// A data directory with a `notes` table (indexed by rank) holding
  /// `count` rows, every row and index key moved to its legacy position.
  private func makeLegacyDatabase(at directory: URL, rows count: Int) async throws {
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let notes = try await catalog.create(try TableSchema(
      name: "notes",
      columns: [Column(name: "owner", type: .text), Column(name: "note", type: .text), Column(name: "rank", type: .number)],
      primaryKey: ["owner", "note"],
      indexes: [IndexSchema(name: "byRank", columns: ["rank"])]))
    for number in 0..<count {
      try await catalog.insert(try Document([
        DocumentField("owner", .text("u\(number % 3)")), DocumentField("note", .text("n\(number)")),
        DocumentField("rank", .number(Number(Int64(number * 7 - 50)))),
      ]), into: notes)
    }
    var batch = WriteBatch()
    for space in [UInt8(ascii: "t"), UInt8(ascii: "i")] {
      for entry in try await database.scanKeys(from: [32, space, 0, 1], to: [32, space, 0, 2]) {
        batch.delete(entry.key)
        batch.put(entry.value, for: try KeyspaceKeyBytes.shiftingExponents(of: entry.key, by: -1))
      }
    }
    try await database.writeBatch(batch)
    try await database.close()
  }

  /// Every key and value of the row and index keyspaces.
  private func rowsAndIndexes(of database: Database) async throws -> [KeyValue] {
    try await database.scanKeys(from: [32, 105, 0, 1], to: [32, 105, 0, 2])
      + database.scanKeys(from: [32, 116, 0, 1], to: [32, 116, 0, 2])
  }

  @Test func byteSurgeryMatchesReencoding() throws {
    let keys = try [
      KeyEncoder.encodeTuple([.text("t"), .number(Number(Int64(17))), .text("a\u{0}b"), .number(Number(Int64(-42)))]),
      KeyEncoder.encodeTuple([.text("i"), .number(Number(Int64(3))), .number(try Number("0.25")), .number(Number(Int64(0)))]),
      KeyEncoder.encodeTuple([.text("s"), .text("next"), .bool(true), .null, .number(Number(Int64(-7_000_000)))]),
    ]
    for key in keys {
      for shift in [-1, 1] {
        #expect(try KeyspaceKeyBytes.shiftingExponents(of: key, by: shift)
          == KeyspaceKeyBytes.encode(KeyspaceKeyBytes.components(of: key), exponentShift: shift))
      }
      #expect(try KeyspaceKeyBytes.shiftingExponents(of: KeyspaceKeyBytes.shiftingExponents(of: key, by: -1), by: 1) == key)
    }
  }

  /// Every legacy row and index key moves exactly once with its value, and
  /// a second run finds nothing left to move.
  @Test func everyLegacyKeyMovesOnce() async throws {
    try await withDirectory { directory in
      try await makeLegacyDatabase(at: directory, rows: 240)
      let legacy = try Database(directory: directory)
      let before = try await rowsAndIndexes(of: legacy)
      try await legacy.close()
      #expect(before.count == 480)

      let database = try Database(directory: directory)
      let migration = KeyspaceNumberEncodingMigration()
      let summary = try await migration.apply(to: database) { _ in }
      #expect(summary.hasPrefix("rewrote 480 legacy keys"))
      try await migration.verify(database)
      let after = try await rowsAndIndexes(of: database)
      let expected = try before.map { KeyValue(key: try KeyspaceKeyBytes.shiftingExponents(of: $0.key, by: 1), value: $0.value) }
      #expect(Dictionary(uniqueKeysWithValues: after.map { ($0.key, $0.value) })
        == Dictionary(uniqueKeysWithValues: expected.map { ($0.key, $0.value) }))
      let rows = try await database.tables().query(Query(table: try #require(try await database.tables().table(named: "notes"))))
      #expect(rows.count == 240)
      #expect(try await migration.apply(to: database) { _ in }.hasPrefix("rewrote 0 legacy keys"))
      try await database.close()
    }
  }

  /// Index keys carry index ids, which the catalog keeps beside the table
  /// ids; a legacy index key is placed by its index id.
  @Test func legacyIndexKeysMoveByIndexId() async throws {
    try await withDirectory { directory in
      try await makeLegacyDatabase(at: directory, rows: 5)
      let database = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
      let notes = try #require(try await database.tables().table(named: "notes"))
      let ranked = try await database.tables().query(Query(table: notes, orders: [Order(column: "rank")]))
      #expect(ranked.count == 5)
      try await database.close()
    }
  }

  /// A target already holding the same bytes, and staying, is the same row
  /// written twice: the move takes it.
  @Test func aTargetHoldingTheSameRowIsTaken() async throws {
    try await withDirectory { directory in
      let key = try await makeDatabase(at: directory)
      let database = try Database(directory: directory)
      let value = try #require(try await database.readKey(key))
      try await database.close()
      let legacy = try await writeLegacy(key, in: directory, keepingSpecificationValue: value)
      let migrated = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
      #expect(try await migrated.readKey(legacy) == nil)
      #expect(try await migrated.readKey(key) == value)
      try await migrated.close()
    }
  }

  /// A move landing on a key that is itself moving conflicts, even with the
  /// same bytes, and so does one landing on different bytes.
  @Test func movesOntoMovingOrDifferentKeysConflict() throws {
    let catalog = KeyspaceCatalog(tables: [1: "notes"], indexes: [:])
    let specification = try KeyEncoder.encodeTuple([.text("t"), .number(Number(Int64(1))), .text("u"), .text("n")])
    let legacy = try KeyspaceKeyBytes.shiftingExponents(of: specification, by: -1)
    let value = Array("row".utf8)
    var rewriter = try KeyspaceRewriter(catalog: catalog)
    // `legacy` reads as table 1's legacy key, so it moves: a move onto it conflicts.
    _ = try rewriter.store(legacy, candidates: [
      RewriteCandidate(stream: KeyspaceRewriter.original, value: value), RewriteCandidate(stream: KeyspaceRewriter.moved, value: value),
    ])
    #expect(rewriter.refusal.conflictCount == 1)
    // `specification` stays: the same bytes are taken, different bytes conflict.
    #expect(try rewriter.store(specification, candidates: [
      RewriteCandidate(stream: KeyspaceRewriter.original, value: value), RewriteCandidate(stream: KeyspaceRewriter.moved, value: value),
    ]) == value)
    #expect(rewriter.refusal.conflictCount == 1)
    _ = try rewriter.store(specification, candidates: [
      RewriteCandidate(stream: KeyspaceRewriter.original, value: value), RewriteCandidate(stream: KeyspaceRewriter.moved, value: [1]),
    ])
    #expect(rewriter.refusal.conflictCount == 2)
    // An original that moves is dropped from where it was.
    #expect(try rewriter.store(legacy, candidates: [RewriteCandidate(stream: KeyspaceRewriter.original, value: value)]) == nil)
    #expect(throws: KeyspaceMigrationRefusal.self) { try rewriter.finish() }
  }

  /// A database the real run refuses: one unresolved row key (its id names
  /// no table under either reading) and one conflict (a legacy row whose
  /// target holds other bytes), beside 30 legacy rows that move.
  private func makeRefusedDatabase(at directory: URL) async throws {
    let key = try await makeDatabase(at: directory)
    _ = try await writeLegacy(key, in: directory, keepingSpecificationValue: Array("different".utf8))
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let notes = try #require(try await catalog.table(named: "notes"))
    for number in 0..<30 {
      try await catalog.insert(try Document([
        DocumentField("owner", .text("v")), DocumentField("note", .text("m\(number)")), DocumentField("rank", .number(Number(Int64(number)))),
      ]), into: notes)
    }
    var batch = WriteBatch()
    for entry in try await database.scanKeys(from: [32, 116, 0, 1], to: [32, 116, 0, 2]) where entry.key.contains(UInt8(ascii: "m")) {
      batch.delete(entry.key)
      batch.put(entry.value, for: try KeyspaceKeyBytes.shiftingExponents(of: entry.key, by: -1))
    }
    // Two steps down, the id reads 0.01 or 0.1: no table either way.
    let stray = try KeyspaceKeyBytes.shiftingExponents(of: key, by: -2)
    batch.put(Array("stray".utf8), for: stray)
    try await database.writeBatch(batch)
    try await database.close()
  }

  /// The survey decides through the run's own rewriter, so it reports
  /// exactly the keys the run refuses, and changes nothing.
  @Test func theSurveyReportsWhatTheRunRefuses() async throws {
    try await withDirectory { directory in
      try await makeRefusedDatabase(at: directory)
      let survey = try #require(try await HarmonyMigrations.surveyKeyspaceEncoding(directory: directory) { _ in })
      #expect(survey.wouldRefuse)
      #expect(survey.totals.rewritten == 31)
      #expect(survey.unresolved.count == 1 && survey.conflicts.count == 1)
      #expect(survey.conflicts.first?.reason == .targetHoldsDifferentBytes)
      #expect(survey.unresolved.first?.specificationName == nil && survey.unresolved.first?.legacyName == nil)
      #expect(survey.lines.last == "migration 1 would refuse and roll back")

      let database = try Database(directory: directory)
      let before = try await database.scanKeys(from: [], to: [255])
      let refusal: KeyspaceMigrationRefusal
      do {
        _ = try await KeyspaceNumberEncodingMigration().apply(to: database) { _ in }
        Issue.record("the run did not refuse")
        try await database.close()
        return
      } catch let error as KeyspaceMigrationRefusal {
        refusal = error
      }
      #expect(refusal.unresolved == survey.unresolved.map(\.key))
      #expect(refusal.conflicts == survey.conflicts.map(\.source))
      #expect(try await database.scanKeys(from: [], to: [255]) == before)
      try await database.close()
    }
  }

  /// A checkpoint of a stopped server's database is refused while the
  /// database is open, and works as the base of a survey and a rehearsal.
  @Test func checkpointsFeedSurveysAndRehearsals() async throws {
    try await withDirectory { directory in
      try await makeLegacyDatabase(at: directory, rows: 12)
      let copy = directory.deletingLastPathComponent().appending(path: directory.lastPathComponent + "-copy", directoryHint: .isDirectory)
      defer {
        do { try FileManager.default.removeItem(at: copy) } catch { Issue.record("could not remove \(copy.path): \(error)") }
      }
      let open = try Database(directory: directory)
      #expect(throws: KwiftDBError.self) { try HarmonyMigrations.migrator(dataDirectory: directory).checkpoint(into: copy) }
      try await open.close()
      try HarmonyMigrations.migrator(dataDirectory: directory).checkpoint(into: copy)

      let survey = try #require(try await HarmonyMigrations.surveyKeyspaceEncoding(directory: copy) { _ in })
      #expect(!survey.wouldRefuse)
      #expect(survey.totals.rewritten == 24)
      let rehearsed = try await HarmonyMigrations.migrator(dataDirectory: copy).rehearse { _ in }
      #expect(rehearsed.map(\.id) == HarmonyMigrations.all.map(\.id))
      #expect(rehearsed.first?.summary.hasPrefix("rewrote 24 legacy keys") == true)
      #expect(try await HarmonyMigrations.migrator(dataDirectory: directory).status().applied.isEmpty)
    }
  }

  /// A checkpoint is refused while a migration run is unfinished: the copy
  /// would not be the database the server serves after it restores.
  @Test func checkpointsRefuseAnInterruptedRun() async throws {
    try await withDirectory { directory in
      _ = try await makeDatabase(at: directory)
      let checkpoints = directory.appending(path: HarmonyMigrations.checkpointsName, directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: checkpoints, withIntermediateDirectories: true)
      try Data("001-before-1".utf8).write(to: checkpoints.appending(path: "RUN-IN-PROGRESS"))
      let copy = directory.appending(path: "copy", directoryHint: .isDirectory)
      #expect(throws: MigrationError.self) { try HarmonyMigrations.migrator(dataDirectory: directory).checkpoint(into: copy) }
      #expect(!FileManager.default.fileExists(atPath: copy.path))
    }
  }
}
