import HarmonyCore

/// The arguments of `harmony-memory-document-write`.
struct MemoryDocumentWrite: Codable, Sendable {
  var owner: String
  var document: String
  /// The document version the librarian read; the write happens only while
  /// the row is still at it, so a hand edit in between is never overwritten
  /// and a repeated call changes nothing.
  var base: Int64
  /// The personality the document was written in, stamped on the row
  /// (docs/DATA.md, Personality).
  var voice: Personality
  /// The `memory_history` detail.
  var detail: String
  /// The `memory_history` changes: what the write changed.
  var changes: String? = nil
  /// The `memory_history` reason: why it was made.
  var reason: String? = nil
  var at: Int64
}
