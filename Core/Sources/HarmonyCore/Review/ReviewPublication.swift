/// What an adapter did with a decision (docs/REVIEW.md, Adapters).
public struct ReviewPublication: Codable, Sendable, Hashable {
  public enum Outcome: String, Codable, Sendable, Hashable {
    /// The decision is in the version control system.
    case published
    /// The change moved to a newer revision first; nothing was written.
    case superseded
  }

  public var outcome: Outcome
  /// Where a person sees it; nil when the system has no page for it.
  public var url: String?
  /// One line on what was written, such as "3 comments, 5 of 7 files approved".
  public var note: String

  public init(outcome: Outcome, url: String? = nil, note: String) {
    self.outcome = outcome
    self.url = url
    self.note = note
  }
}
