/// One row of the `memory_documents` table: the profile document built from the
/// memories, and the state of the backfill run.
public struct MemoryDocumentRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// The profile, as Markdown.
  public var document: String
  /// Counts each change to the document.
  public var version: Int64
  /// The personality the document and the memory pages are written in; nil
  /// for memory written before voices (docs/DATA.md, Personality).
  public var voice: Personality?
  /// When a person last edited the document by hand, or nil when only the model has.
  public var manualEdited: Int64?
  /// When the document last changed, or nil.
  public var updated: Int64?
  public var backfill: MemoryBackfill?

  public init(owner: String, document: String, version: Int64, voice: Personality? = nil, manualEdited: Int64? = nil, updated: Int64? = nil, backfill: MemoryBackfill? = nil) {
    self.owner = owner
    self.document = document
    self.version = version
    self.voice = voice
    self.manualEdited = manualEdited
    self.updated = updated
    self.backfill = backfill
  }
}
