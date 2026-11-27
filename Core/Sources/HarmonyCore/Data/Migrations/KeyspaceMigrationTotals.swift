/// What migration 1 found in one keyspace, or over all it reads.
public struct KeyspaceMigrationTotals: Sendable, Equatable {
  /// Keys read.
  public var scanned = 0
  /// Keys already in the specification encoding.
  public var correct = 0
  /// Keys carrying no number to migrate.
  public var notNumeric = 0
  /// Keys moved to their specification position.
  public var rewritten = 0
  /// Keys no reading places.
  public var unresolved = 0
  /// Moves whose target is taken.
  public var conflicts = 0

  /// The sum of two totals.
  static func + (lhs: KeyspaceMigrationTotals, rhs: KeyspaceMigrationTotals) -> KeyspaceMigrationTotals {
    KeyspaceMigrationTotals(
      scanned: lhs.scanned + rhs.scanned, correct: lhs.correct + rhs.correct, notNumeric: lhs.notNumeric + rhs.notNumeric,
      rewritten: lhs.rewritten + rhs.rewritten, unresolved: lhs.unresolved + rhs.unresolved,
      conflicts: lhs.conflicts + rhs.conflicts)
  }
}
