/// One `memory_history` entry as a conversation's turn is told it
/// (docs/DATA.md, Memory in prompts).
public struct AgentMemoryChange: Sendable, Equatable {
  /// What an entry changed.
  public enum Subject: Sendable, Equatable {
    /// The profile: the entry's detail, and what it changed when known.
    case profile(detail: String, changes: String?)
    /// A memory page, by id: its index line now, or nil when it no longer
    /// exists.
    case page(id: String, line: String?)
  }

  /// The entry's number in the person's trail.
  public var entry: Int64
  /// What it changed.
  public var subject: Subject

  public init(entry: Int64, subject: Subject) {
    self.entry = entry
    self.subject = subject
  }
}
