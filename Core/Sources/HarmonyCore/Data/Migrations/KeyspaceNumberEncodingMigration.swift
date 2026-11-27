import Foundation
import KwiftDB

/// Migration 1: rewrites every key written in the legacy numeric key encoding
/// into the specification encoding (`LegacyNumericKeyCompatibility` in
/// KwiftDB describes the incident).
///
/// Before 2026-11-26 KwiftDB wrote every nonzero number's exponent one lower
/// than the specification. The two encodings collide: a single-digit table id
/// written in the specification encoding is byte-identical to the id ten
/// times larger written in the legacy encoding, so where both readings name a
/// real table, the row's shape decides (``KeyspaceDecision``).
///
/// The rewrite is byte surgery, not re-encoding: a legacy number differs from
/// its specification form only in the biased exponent field, exactly one
/// lower, so adding one to that field migrates the component.
///
/// Rows, indexes, the catalog and the sequence keyspaces (`t`, `i`, `c`, `s`,
/// `r`) are migrated. Stream chunks (`d`) are not: streams carry text only
/// while a reply streams, and nothing streams before the server starts.
///
/// The migration refuses to guess. A key it cannot place, or a rewrite whose
/// target already holds different bytes, fails it, and the migrator restores
/// the database; the error lists the keys.
struct KeyspaceNumberEncodingMigration: DatabaseMigration {
  let id = 1
  let name = "keyspace-number-encoding"

  /// How many rewrites go into one write batch.
  var batchSize = 20_000

  /// The keyspaces the migration reads, by their one-letter name's byte.
  static let keyspaces: [UInt8] = Array("ticsr".utf8)

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let survey = try await Self.survey(database)
    log("keyspace-number-encoding: scanned \(survey.scanned) keys, \(survey.rewrites.count) to rewrite")
    guard survey.unresolved.isEmpty, survey.conflicts.isEmpty else {
      throw KeyspaceMigrationRefusal(unresolved: survey.unresolved, conflicts: survey.conflicts)
    }
    var batch = WriteBatch()
    var written = 0
    for rewrite in survey.rewrites {
      batch.put(rewrite.value, for: rewrite.target)
      batch.delete(rewrite.source)
      if batch.operations.count >= batchSize * 2 {
        try await database.writeBatch(batch)
        written += batch.operations.count / 2
        batch = WriteBatch()
        log("keyspace-number-encoding: rewritten \(written) of \(survey.rewrites.count)")
      }
    }
    try await database.writeBatch(batch)
    return "rewrote \(survey.rewrites.count) legacy keys; \(survey.correct) already correct, \(survey.notNumeric) carry no numbers"
  }

  /// Nothing the decision rules call legacy is left.
  func verify(_ database: Database) async throws {
    let survey = try await Self.survey(database)
    guard survey.rewrites.isEmpty, survey.unresolved.isEmpty, survey.conflicts.isEmpty else {
      throw KeyspaceMigrationRefusal(
        unresolved: survey.unresolved + survey.rewrites.map(\.source), conflicts: survey.conflicts)
    }
  }

  /// One key's move from its legacy position to its specification one.
  struct Rewrite: Sendable {
    var source: [UInt8]
    var target: [UInt8]
    var value: [UInt8]
  }

  /// What a read-only pass over the keyspaces found.
  struct Survey: Sendable {
    var scanned = 0
    var correct = 0
    var notNumeric = 0
    var rewrites: [Rewrite] = []
    var unresolved: [[UInt8]] = []
    var conflicts: [[UInt8]] = []
  }

  /// Classifies every key, streaming, so memory holds only the keys to
  /// rewrite. Then checks each rewrite's target: a target already holding
  /// different bytes, or claimed by two sources, is a conflict; one holding
  /// the same bytes is the same row written twice, safe to replace.
  static func survey(_ database: Database) async throws -> Survey {
    let catalogIds = try await catalogIds(database)
    var survey = Survey()
    for space in keyspaces {
      var found = Survey()
      try await database.scanEach(from: [32, space, 0, 1], to: [32, space, 0, 2]) { entry in
        found.scanned += 1
        switch try KeyspaceDecision.of(entry, catalogIds: catalogIds) {
        case .correct:
          found.correct += 1
        case .notNumeric:
          found.notNumeric += 1
        case .unresolved:
          found.unresolved.append(entry.key)
        case .rewriteLegacy:
          let target = try KeyspaceKeyBytes.encode(KeyspaceKeyBytes.components(of: entry.key), exponentShift: 1)
          if target == entry.key {
            found.correct += 1
          } else {
            found.rewrites.append(Rewrite(source: entry.key, target: target, value: entry.value))
          }
        }
      }
      survey.scanned += found.scanned
      survey.correct += found.correct
      survey.notNumeric += found.notNumeric
      survey.rewrites += found.rewrites
      survey.unresolved += found.unresolved
    }

    var targets = Set<[UInt8]>()
    var checked: [Rewrite] = []
    for rewrite in survey.rewrites {
      guard targets.insert(rewrite.target).inserted else {
        survey.conflicts.append(rewrite.source)
        continue
      }
      if let existing = try await database.readKey(rewrite.target), existing != rewrite.value {
        survey.conflicts.append(rewrite.source)
        continue
      }
      checked.append(rewrite)
    }
    survey.rewrites = checked
    return survey
  }

  /// The catalog's table names by id, read from raw catalog keys so the
  /// numbers inside need no particular key encoding.
  static func catalogIds(_ database: Database) async throws -> [Int: String] {
    var ids: [Int: String] = [:]
    let prefix: [UInt8] = [32, 99, 0, 1, 32] + Array("table".utf8) + [0, 1]
    var end = prefix
    end[end.count - 1] = 2
    for entry in try await database.scanKeys(from: prefix, to: end) where entry.key.starts(with: prefix) {
      let components = try KeyspaceKeyBytes.components(of: entry.key)
      guard components.count == 3, case .text(let name) = components[2] else {
        throw KwiftDBError.corruptStorage("catalog key \(KeyspaceMigrationRefusal.hex(entry.key)) is not (c, table, name)")
      }
      guard case .document(let document) = try ValueCodec.decode(Data(entry.value)),
            case .number(let id)? = document["id"] ?? nil,
            let integer = Int(id.description)
      else {
        throw KwiftDBError.corruptStorage("catalog entry for table \(name) has no integer id")
      }
      ids[integer] = name
    }
    return ids
  }
}
