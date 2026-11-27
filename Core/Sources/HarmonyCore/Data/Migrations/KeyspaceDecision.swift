/// What the keyspace number-encoding migration does with one key
/// (``KeyspaceClassifier`` decides).
///
/// Row keys decide by table id and, where both readings of the id name a real
/// table, by which table's schema the row's fields satisfy. Index keys decide
/// by index id alone. Sequence keys (`s`, `r`) decide by whether their
/// specification reading is an integer.
enum KeyspaceDecision: Sendable, Equatable {
  /// Already specification-encoded; nothing to write.
  case correct
  /// Legacy-encoded; rewrite with every exponent shifted one higher.
  case rewriteLegacy
  /// Neither reading can be proved: both name tables the row's shape fits
  /// equally, or neither names a table. Only a person can place it.
  case unresolved
  /// Carries no numeric table id or sequence, or does not parse.
  case notNumeric
}
