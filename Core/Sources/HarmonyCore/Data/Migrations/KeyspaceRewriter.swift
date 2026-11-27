import KwiftDB

/// Migration 1's ``StoreRewriter``: what each key of the migrated keyspaces
/// becomes, decided by ``KeyspaceClassifier``.
///
/// It answers in two streams. Stream ``original`` is every pair at its own
/// key; stream ``moved`` is every legacy pair at its specification key. The
/// shift keeps key order (``KeyspaceKeyBytes/shiftingExponents(of:by:)``),
/// so both streams ascend, and it is injective, so two moved pairs never
/// share a key. Where they meet, ``store(_:candidates:)`` applies the
/// migration's rules:
///
/// - an original key that moves is dropped from where it was;
/// - a moved pair landing on a key already there takes it only when that
///   key holds the same bytes and stays (the same row written twice);
///   different bytes, or a key that is itself moving, is a conflict.
///
/// Unresolved keys and conflicts are collected, up to
/// ``KeyspaceMigrationRefusal/listed`` of each, and refuse the rewrite
/// before anything is installed. The real run stops at the listed limit; a
/// survey (``stopsAtListedLimit`` false) goes on, so its counts are whole.
/// Both decide every key through this one type, so a survey finds exactly
/// what the run would refuse.
struct KeyspaceRewriter: StoreRewriter {
  /// The stream of every pair at its own key.
  static let original = 0
  /// The stream of moved pairs at their specification keys.
  static let moved = 1

  let streamCount = 2
  /// Decides the moved stream's pairs.
  private var movedClassifier: KeyspaceClassifier
  /// Decides whether an original key moves; a separate classifier, since
  /// the streams stand at different keys.
  private var originalClassifier: KeyspaceClassifier
  /// Whether reaching ``KeyspaceMigrationRefusal/listed`` unresolved keys
  /// or conflicts stops the rewrite at once.
  let stopsAtListedLimit: Bool
  /// Counts per migrated keyspace, by its letter's byte.
  private(set) var keyspaces: [UInt8: KeyspaceMigrationTotals] = [:]
  private(set) var refusal = KeyspaceMigrationRefusal()
  /// The first unresolved pairs, with their values, up to the listed limit.
  private(set) var unresolvedPairs: [KeyValue] = []
  /// The first conflicts, up to the listed limit.
  private(set) var conflicts: [KeyspaceConflict] = []

  /// The counts over every migrated keyspace.
  var totals: KeyspaceMigrationTotals { keyspaces.values.reduce(KeyspaceMigrationTotals(), +) }

  /// The classifier the moved stream decides with, for describing keys.
  var classifier: KeyspaceClassifier { movedClassifier }

  init(catalog: KeyspaceCatalog, stopsAtListedLimit: Bool = true) throws {
    movedClassifier = try KeyspaceClassifier(catalog: catalog)
    originalClassifier = movedClassifier
    self.stopsAtListedLimit = stopsAtListedLimit
  }

  mutating func map(_ pair: KeyValue, inStream stream: Int) throws -> KeyValue? {
    guard stream == Self.moved else { return pair }
    guard Self.isMigrated(pair.key) else { return nil }
    let space = pair.key[1]
    keyspaces[space, default: KeyspaceMigrationTotals()].scanned += 1
    switch movedClassifier.decide(pair) {
    case .correct:
      keyspaces[space, default: KeyspaceMigrationTotals()].correct += 1
    case .notNumeric:
      keyspaces[space, default: KeyspaceMigrationTotals()].notNumeric += 1
    case .unresolved:
      keyspaces[space, default: KeyspaceMigrationTotals()].unresolved += 1
      refusal.unresolvedCount += 1
      if refusal.unresolved.count < KeyspaceMigrationRefusal.listed {
        refusal.unresolved.append(pair.key)
        unresolvedPairs.append(pair)
      }
      if stopsAtListedLimit, refusal.unresolvedCount >= KeyspaceMigrationRefusal.listed { throw refusal }
    case .rewriteLegacy:
      let target = try KeyspaceKeyBytes.shiftingExponents(of: pair.key, by: 1)
      guard target != pair.key else {
        keyspaces[space, default: KeyspaceMigrationTotals()].correct += 1
        return nil
      }
      keyspaces[space, default: KeyspaceMigrationTotals()].rewritten += 1
      return KeyValue(key: target, value: pair.value)
    }
    return nil
  }

  mutating func store(_ key: [UInt8], candidates: [RewriteCandidate]) throws -> [UInt8]? {
    let original = candidates.first { $0.stream == Self.original }
    let moved = candidates.first { $0.stream == Self.moved }
    let originalMoves = try original.map { try moves(KeyValue(key: key, value: $0.value)) } ?? false
    guard let moved else { return originalMoves ? nil : original?.value }
    if let original, originalMoves || original.value != moved.value {
      let source = try KeyspaceKeyBytes.shiftingExponents(of: key, by: -1)
      keyspaces[key[1], default: KeyspaceMigrationTotals()].conflicts += 1
      refusal.conflictCount += 1
      if refusal.conflicts.count < KeyspaceMigrationRefusal.listed {
        refusal.conflicts.append(source)
        conflicts.append(KeyspaceConflict(
          source: source, target: key, reason: originalMoves ? .targetIsMoving : .targetHoldsDifferentBytes))
      }
      if stopsAtListedLimit, refusal.conflictCount >= KeyspaceMigrationRefusal.listed { throw refusal }
    }
    return moved.value
  }

  func finish() throws {
    if refusal.unresolvedCount > 0 || refusal.conflictCount > 0 { throw refusal }
  }

  /// Whether an original pair moves: it is in a migrated keyspace, the rules
  /// call it legacy, and the shift changes its key.
  private mutating func moves(_ pair: KeyValue) throws -> Bool {
    guard Self.isMigrated(pair.key), originalClassifier.decide(pair) == .rewriteLegacy else { return false }
    return try KeyspaceKeyBytes.shiftingExponents(of: pair.key, by: 1) != pair.key
  }

  /// Whether `key` is in one of the keyspaces the migration reads.
  static func isMigrated(_ key: [UInt8]) -> Bool {
    key.count > 1 && key[0] == 32 && KeyspaceNumberEncodingMigration.keyspaces.contains(key[1])
  }
}
