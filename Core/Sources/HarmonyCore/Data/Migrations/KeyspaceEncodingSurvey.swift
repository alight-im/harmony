import Foundation

/// What migration 1 would do to a database, found by running its rewrite's
/// merge and decisions without writing anything (`harmony-migrations
/// survey`). It decides every key through the same ``KeyspaceRewriter`` the
/// real run uses, so what it reports is exactly what the run would refuse.
public struct KeyspaceEncodingSurvey: Sendable {
  /// Counts per keyspace letter.
  public var keyspaces: [String: KeyspaceMigrationTotals]
  /// The first unresolved keys, described, up to twenty.
  public var unresolved: [KeyspaceUnresolvedKey]
  /// The first conflicts, up to twenty.
  public var conflicts: [KeyspaceConflict]
  /// Pairs the rewrite would write, and their raw size.
  public var pairs: Int
  public var bytes: UInt64
  /// How long the survey took.
  public var duration: Duration

  /// The counts over every keyspace.
  public var totals: KeyspaceMigrationTotals { keyspaces.values.reduce(KeyspaceMigrationTotals(), +) }

  /// Whether the real run would refuse and roll back.
  public var wouldRefuse: Bool { totals.unresolved > 0 || totals.conflicts > 0 }

  /// The report, line by line.
  public var lines: [String] {
    var lines: [String] = []
    for space in keyspaces.keys.sorted() {
      let counts = keyspaces[space] ?? KeyspaceMigrationTotals()
      lines.append(
        "keyspace \(space): scanned \(counts.scanned), rewrite \(counts.rewritten), correct \(counts.correct), "
          + "not numeric \(counts.notNumeric), unresolved \(counts.unresolved), conflicts \(counts.conflicts)")
    }
    let totals = totals
    lines.append("total: scanned \(totals.scanned), rewrite \(totals.rewritten), unresolved \(totals.unresolved), conflicts \(totals.conflicts)")
    lines.append("the rewrite would write \(pairs) keys, \(bytes / 1_048_576) MB raw; surveyed in \(duration)")
    for key in unresolved {
      lines.append("unresolved \(KeyspaceMigrationRefusal.hex(key.key)) \(key.components)")
      lines.append("  id names: specification \(key.specificationName ?? "nothing"), legacy \(key.legacyName ?? "nothing")")
      if !key.fields.isEmpty {
        lines.append("  fields: \(key.fields.joined(separator: ", ")); fits: \(key.fits.isEmpty ? "no table" : key.fits.joined(separator: ", "))")
      }
    }
    for conflict in conflicts {
      lines.append(
        "conflict \(KeyspaceMigrationRefusal.hex(conflict.source)) -> \(KeyspaceMigrationRefusal.hex(conflict.target)): \(conflict.reason.rawValue)")
    }
    lines.append(wouldRefuse ? "migration 1 would refuse and roll back" : "migration 1 would succeed")
    return lines
  }
}
