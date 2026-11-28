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
  /// The `memory_history` entries the write adds, in order: one for each
  /// conversation whose facts a fold took in, so each conversation's own
  /// facts can be kept from it (docs/DATA.md, Memory in prompts).
  var history: [MemoryHistoryNote]
  var at: Int64
  /// Whether `document` is the work profile: it is written to
  /// `memory_documents.work`, checked against `workVersion`, and its entries
  /// are `work-profile` ones (docs/DATA.md, Work memory). `voice` is then
  /// left as it is.
  var work = false
}
