/// One `memory_history` entry a librarian write adds: what it says, and the
/// conversation that caused it (docs/DATA.md, Memory).
struct MemoryHistoryNote: Codable, Sendable, Equatable {
  /// The entry's detail.
  var detail: String
  /// What the write changed.
  var changes: String? = nil
  /// Why it was made.
  var reason: String? = nil
  /// The conversation that caused it; nil when none did alone.
  var conversation: String? = nil
}
