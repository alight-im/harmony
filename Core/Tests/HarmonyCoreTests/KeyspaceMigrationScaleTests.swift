import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

#if canImport(Darwin)
import Darwin
#endif

/// Migration 1 on a large legacy-encoded Harmony database, for measuring it
/// before running it on production. Runs only when
/// `HARMONY_MIGRATION_SCALE_DIR` names a scratch directory:
///
/// ```sh
/// HARMONY_MIGRATION_SCALE_DIR=/scratch/scale HARMONY_MIGRATION_SCALE_ROWS=1000000 \
///   swift test -c release --filter KeyspaceMigrationScaleTests/generate
/// HARMONY_MIGRATION_SCALE_DIR=/scratch/scale \
///   swift test -c release --filter KeyspaceMigrationScaleTests/migrate
/// ```
///
/// `generate` writes `source`: every Harmony table as the server creates
/// it, and rows of each with their index keys, all at legacy positions,
/// written in random key order so the store ends up layered as a store
/// written over months is. `migrate` checkpoints `source` into `run` and
/// opens `run` through the real migrator, logging each step with the time
/// since the start, and prints the process's peak memory.
@Suite("Keyspace migration at scale", .enabled(if: ProcessInfo.processInfo.environment["HARMONY_MIGRATION_SCALE_DIR"] != nil))
struct KeyspaceMigrationScaleTests {
  static let directory = ProcessInfo.processInfo.environment["HARMONY_MIGRATION_SCALE_DIR"]
    .map { URL(filePath: $0, directoryHint: .isDirectory) }

  /// How much of the generated rows each table gets, by name; other tables get 1.
  static let weights: [String: Int] = [
    "messages": 35, "search_terms": 25, "memory_pages": 8, "conversations": 6, "conversation_index": 6,
    "memory_history": 5, "device_logs": 5, "files": 3,
  ]

  @Test func generate() async throws {
    let directory = try #require(Self.directory)
    let rows = Int(ProcessInfo.processInfo.environment["HARMONY_MIGRATION_SCALE_ROWS"] ?? "") ?? 1_000_000
    let source = directory.appending(path: "source", directoryHint: .isDirectory)
    if FileManager.default.fileExists(atPath: source.path) { try FileManager.default.removeItem(at: source) }
    let database = try Database(directory: source)
    let catalog = await database.tables()
    try await HarmonySchema.install(into: catalog)

    var tables: [(table: Table, weight: Int)] = []
    for table in HarmonyTable.allCases {
      let found = try #require(try await catalog.table(named: table.name))
      tables.append((found, Self.weights[table.name] ?? 1))
      print("table \(table.name) id \(found.id) indexes \(found.indexIDs.map(\.description))")
    }
    let totalWeight = tables.reduce(0) { $0 + $1.weight }
    var random = SplitMix(seed: 2026_11_27)
    var batch = WriteBatch()
    var keys = 0
    let clock = ContinuousClock()
    let started = clock.now
    for number in 0..<rows {
      var pick = Int(random.next() % UInt64(totalWeight))
      let chosen = tables.first { entry in
        pick -= entry.weight
        return pick < 0
      } ?? tables[0]
      let row = try Self.row(of: chosen.table.schema, number: number, random: &random)
      let primary = chosen.table.schema.primaryKey.map { row[$0] ?? .null }
      let rowKey = try KeyEncoder.encodeTuple([.text("t"), .number(chosen.table.id)] + primary)
      batch.put(Array(try ValueCodec.encode(.document(row))), for: try KeyspaceKeyBytes.shiftingExponents(of: rowKey, by: -1))
      for (index, id) in zip(chosen.table.schema.indexes, chosen.table.indexIDs) {
        let indexed = index.columns.map { row[$0] ?? .null }
        let indexKey = try KeyEncoder.encodeTuple([.text("i"), .number(id)] + indexed + primary)
        batch.put([], for: try KeyspaceKeyBytes.shiftingExponents(of: indexKey, by: -1))
      }
      if batch.operations.count >= 20_000 {
        keys += batch.operations.count
        try await database.writeBatch(batch)
        batch = WriteBatch()
        if number % 200_000 < 10_000 { print("generated \(number) rows, \(keys) keys, \(clock.now - started)") }
      }
    }
    keys += batch.operations.count
    try await database.writeBatch(batch)
    try await database.close()
    print("generated \(rows) rows, \(keys) keys in \(clock.now - started); peak RSS \(Self.peakResidentMegabytes()) MB")
  }

  @Test func migrate() async throws {
    let directory = try #require(Self.directory)
    let source = directory.appending(path: "source", directoryHint: .isDirectory)
    let run = directory.appending(path: "run", directoryHint: .isDirectory)
    if FileManager.default.fileExists(atPath: run.path) { try FileManager.default.removeItem(at: run) }
    let original = try Database(directory: source)
    try await original.checkpoint(into: run)
    try await original.close()

    let clock = ContinuousClock()
    let started = clock.now
    let database = try await HarmonyMigrations.migrator(dataDirectory: run).open { line in
      print("[\(clock.now - started), peak \(Self.peakResidentMegabytes()) MB] \(line)")
    }
    try await database.close()
    print("migrated in \(clock.now - started); peak RSS \(Self.peakResidentMegabytes()) MB")
    let status = try await HarmonyMigrations.migrator(dataDirectory: run).status()
    for applied in status.applied { print("migration \(applied.id): \(applied.summary)") }
  }

  /// A row that fits `schema`: every required column and half the optional
  /// ones, sized like Harmony's rows.
  static func row(of schema: TableSchema, number: Int, random: inout SplitMix) throws -> Document {
    var fields: [DocumentField] = []
    for column in schema.columns {
      let primary = schema.primaryKey.contains(column.name)
      if column.optional, !primary, random.next() % 2 == 0 { continue }
      let value: Value
      switch column.type {
      case .text:
        if column.name == "owner" {
          value = .text("user_\(random.next() % 40)")
        } else if primary {
          value = .text("\(column.name)-\(String(random.next(), radix: 36))-\(number)")
        } else {
          value = .text(words(column.name == "text" || column.name == "content" ? 90 : 4, random: &random))
        }
      case .number:
        value = .number(Number(Int64(1_790_000_000_000 + Int64(random.next() % 10_000_000_000))))
      case .bool:
        value = .bool(random.next() % 2 == 0)
      case .bytes:
        value = .bytes((0..<32).map { _ in UInt8(truncatingIfNeeded: random.next()) })
      case .list:
        value = .list((0..<Int(random.next() % 3)).map { _ in .text(words(3, random: &random)) })
      case .document:
        value = .document(try Document([
          DocumentField("provider", .text(words(1, random: &random))), DocumentField("count", .number(Number(Int64(number)))),
        ]))
      case .stream:
        continue
      }
      fields.append(DocumentField(column.name, value))
    }
    return try Document(fields)
  }

  static let vocabulary = [
    "the", "model", "reply", "memory", "project", "search", "harmony", "conversation", "message", "token",
    "stream", "server", "account", "login", "tunnel", "device", "page", "file", "artifact", "preference",
  ]

  static func words(_ count: Int, random: inout SplitMix) -> String {
    (0..<count).map { _ in vocabulary[Int(random.next() % UInt64(vocabulary.count))] }.joined(separator: " ")
  }

  /// The process's peak resident memory, where the platform reports it.
  static func peakResidentMegabytes() -> Int {
    #if canImport(Darwin)
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Int(usage.ru_maxrss) / 1_048_576
    #else
    return -1
    #endif
  }
}

/// A small deterministic generator, so every generated database is the same.
struct SplitMix: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}
