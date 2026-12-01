import HarmonyCore

/// The arguments of `harmony-memory-page-write`.
struct MemoryPageWrite: Codable, Sendable {
  /// The page as it should be; `created` is kept from an existing page.
  var page: MemoryPageRecord
  /// The `memory_history` detail.
  var detail: String
  /// The `memory_history` changes: what the write changed.
  var changes: String? = nil
  /// The `memory_history` reason: why it was made.
  var reason: String? = nil
  /// The conversation that caused the write; nil when none did alone.
  var conversation: String? = nil
}
