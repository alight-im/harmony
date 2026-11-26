/// The V1 settings of one store: key to value, the last record per key winning.
struct LegacySettings: Sendable {
  private(set) var values: [String: LegacyValue] = [:]

  /// Applies one `Setting` record: with a `value` it sets the key, without one it removes it.
  mutating func apply(_ record: LegacyValue) {
    let key = record.text("key")
    if let value = record.field("value") {
      values[key] = value
    } else {
      values.removeValue(forKey: key)
    }
  }

  subscript(key: String) -> LegacyValue? { values[key] }

  /// The keys that start with `prefix`, sorted.
  func keys(withPrefix prefix: String) -> [String] {
    values.keys.filter { $0.hasPrefix(prefix) }.sorted()
  }
}
