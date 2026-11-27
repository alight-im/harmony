/// The keyspace number-encoding migration met keys it will not decide about
/// on its own; a person places them, then the migration runs again.
struct KeyspaceMigrationRefusal: Error, CustomStringConvertible {
  /// Keys neither encoding reading places with certainty.
  var unresolved: [[UInt8]]
  /// Keys whose rewrite target already holds different bytes, or is claimed
  /// by another key.
  var conflicts: [[UInt8]]

  /// How many keys of each kind the description lists.
  static let listed = 20

  var description: String {
    var parts: [String] = []
    if !unresolved.isEmpty {
      parts.append("\(unresolved.count) unresolved keys: " + unresolved.prefix(Self.listed).map(Self.hex).joined(separator: " "))
    }
    if !conflicts.isEmpty {
      parts.append("\(conflicts.count) conflicting keys: " + conflicts.prefix(Self.listed).map(Self.hex).joined(separator: " "))
    }
    return "the keyspace number-encoding migration needs a person: " + parts.joined(separator: "; ")
  }

  /// A key in hex, for logs.
  static func hex(_ key: [UInt8]) -> String {
    let digits = Array("0123456789abcdef")
    return String(key.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0xf)]] })
  }
}
