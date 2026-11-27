/// The keyspace number-encoding migration met keys it will not decide about
/// on its own; a person places them, then the migration runs again.
///
/// The migration stops at the first chunk that holds any such key, so the
/// counts are of what it met before stopping, not of the whole database.
struct KeyspaceMigrationRefusal: Error, CustomStringConvertible {
  /// Keys neither encoding reading places with certainty, up to ``listed``.
  var unresolved: [[UInt8]] = []
  /// How many unresolved keys the migration met.
  var unresolvedCount = 0
  /// Keys whose rewrite target already holds different bytes, or a key that
  /// is itself to be moved, up to ``listed``.
  var conflicts: [[UInt8]] = []
  /// How many conflicting keys the migration met.
  var conflictCount = 0

  /// How many keys of each kind the description lists.
  static let listed = 20

  var description: String {
    var parts: [String] = []
    if unresolvedCount > 0 {
      parts.append("\(unresolvedCount) unresolved keys: " + unresolved.prefix(Self.listed).map(Self.hex).joined(separator: " "))
    }
    if conflictCount > 0 {
      parts.append("\(conflictCount) conflicting keys: " + conflicts.prefix(Self.listed).map(Self.hex).joined(separator: " "))
    }
    return "the keyspace number-encoding migration needs a person: " + parts.joined(separator: "; ")
  }

  /// A key in hex, for logs.
  static func hex(_ key: [UInt8]) -> String {
    let digits = Array("0123456789abcdef")
    return String(key.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0xf)]] })
  }
}
