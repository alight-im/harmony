/// The state of the run that mines every old conversation for memories.
public struct MemoryBackfill: Codable, Sendable, Equatable {
  /// `running`, `completed` or `stopped`.
  public var status: String
  /// Conversations looked at so far.
  public var processed: Int64
  /// Memories added so far.
  public var added: Int64
  /// What went wrong, or nil.
  public var error: String?
  public var updated: Int64

  public init(status: String, processed: Int64, added: Int64, error: String? = nil, updated: Int64) {
    self.status = status
    self.processed = processed
    self.added = added
    self.error = error
    self.updated = updated
  }
}
