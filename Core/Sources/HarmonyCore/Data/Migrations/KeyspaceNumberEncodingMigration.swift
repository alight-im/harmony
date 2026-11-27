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
/// real table, the row's shape decides (``KeyspaceClassifier``).
///
/// The rewrite is byte surgery, not re-encoding: a legacy number differs from
/// its specification form only in the biased exponent field, exactly one
/// lower, so adding one to that field migrates the component.
///
/// Rows, indexes, the catalog and the sequence keyspaces (`t`, `i`, `c`, `s`,
/// `r`) are migrated. Stream chunks (`d`) are not: streams carry text only
/// while a reply streams, and nothing streams before the server starts.
///
/// The migration is one bulk rewrite of the store (KwiftDB's
/// `Database.rewrite`): every key read once, every table written once at
/// the level the store's size fits, and the new tables installed in place
/// of the old in one manifest write. ``KeyspaceRewriter`` decides what each
/// key becomes. Memory holds one block per table run being merged and the
/// tables being written, whatever the store's size.
///
/// The migration refuses to guess. A key it cannot place, or a move whose
/// target already holds different bytes or a key that is itself moving,
/// fails it before anything is installed; the error lists the keys.
struct KeyspaceNumberEncodingMigration: DatabaseMigration {
  let id = 1
  let name = "keyspace-number-encoding"

  /// How often progress is logged.
  var progressInterval = Duration.seconds(3)

  /// The keyspaces the migration reads, by their one-letter name's byte.
  static let keyspaces: [UInt8] = Array("ticsr".utf8)

  /// The range the rewrite reads: from the first migrated keyspace to the
  /// end of the last. Keyspaces between them pass through unchanged.
  static let range = KeyRange(start: start(of: UInt8(ascii: "c")), end: end(of: UInt8(ascii: "t")))

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let rewriter = try KeyspaceRewriter(catalog: try await KeyspaceCatalog.read(database))
    let clock = ContinuousClock()
    let started = clock.now
    let name = name
    let (finished, summary) = try await database.rewrite([Self.range], with: rewriter, reportingEvery: progressInterval) { progress in
      let seconds = max((clock.now - started) / .seconds(1), 0.001)
      log("\(name): wrote \(progress.pairs) keys, \(progress.bytes / 1_048_576) MB, \(Int(Double(progress.pairs) / seconds)) keys/s, \(Int(seconds)) s")
    }
    let seconds = (clock.now - started) / .seconds(1)
    log("\(name): wrote \(summary.pairs) keys in \(summary.tables) tables (\(summary.bytes / 1_048_576) MB, level \(summary.level)) in \(Int(seconds)) s")
    let totals = finished.totals
    return "rewrote \(totals.rewritten) legacy keys; \(totals.correct) already correct, \(totals.notNumeric) carry no numbers"
  }

  /// What the migration would do to `database`, found without writing
  /// anything: the rewrite's merge and decisions, through the same
  /// ``KeyspaceRewriter``, counting every problem instead of stopping at the
  /// twentieth.
  static func survey(_ database: Database, log: @Sendable (String) -> Void) async throws -> KeyspaceEncodingSurvey {
    let clock = ContinuousClock()
    let started = clock.now
    let rewriter = try KeyspaceRewriter(catalog: try await KeyspaceCatalog.read(database), stopsAtListedLimit: false)
    let (surveyed, summary) = try await database.surveyRewrite([range], with: rewriter) { progress in
      let seconds = max((clock.now - started) / .seconds(1), 0.001)
      log("survey: read through \(progress.pairs) keys, \(Int(Double(progress.pairs) / seconds)) keys/s, \(Int(seconds)) s")
    }
    var classifier = surveyed.classifier
    return KeyspaceEncodingSurvey(
      keyspaces: Dictionary(uniqueKeysWithValues: surveyed.keyspaces.map { (String(UnicodeScalar($0.key)), $0.value) }),
      unresolved: surveyed.unresolvedPairs.map { KeyspaceUnresolvedKey.describe($0, classifier: &classifier) },
      conflicts: surveyed.conflicts, pairs: summary.pairs, bytes: summary.bytes, duration: clock.now - started)
  }

  /// Nothing the decision rules call legacy or cannot place is left. Streams
  /// every key and stops at the first that fails.
  func verify(_ database: Database) async throws {
    var classifier = try KeyspaceClassifier(catalog: try await KeyspaceCatalog.read(database))
    for space in Self.keyspaces {
      var found: [UInt8]?
      try await database.scan(from: Self.start(of: space), to: Self.end(of: space)) { entry in
        switch classifier.decide(entry) {
        case .correct, .notNumeric:
          return true
        case .unresolved:
          found = entry.key
        case .rewriteLegacy:
          guard try KeyspaceKeyBytes.shiftingExponents(of: entry.key, by: 1) != entry.key else { return true }
          found = entry.key
        }
        return false
      }
      if let found { throw KeyspaceMigrationRefusal(unresolved: [found], unresolvedCount: 1) }
    }
  }

  /// The first key of a keyspace, `(space, …)`.
  static func start(of space: UInt8) -> [UInt8] { [32, space, 0, 1] }
  /// The key after a keyspace's last.
  static func end(of space: UInt8) -> [UInt8] { [32, space, 0, 2] }
}
