import HarmonyCore

/// The arguments of `harmony-memory-remember`.
struct MemoryRemember: Codable, Sendable {
  /// The memory row; its id is made before the call, so a repeated call finds it.
  var record: MemoryRecord
}
