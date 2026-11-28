/// What an adapter did with a decision: `vcs.publish`'s answer.
public struct HSRReviewPublication: Codable, Sendable, Hashable {
  public enum Outcome: String, Codable, Sendable, Hashable {
    /// The decision is in the version control system.
    case published
    /// The change has a newer revision; nothing was written.
    case superseded
  }

  public var outcome: Outcome
  public var url: String?
  /// One line on what was written.
  public var note: String

  public init(outcome: Outcome, url: String? = nil, note: String) {
    self.outcome = outcome
    self.url = url
    self.note = note
  }
}
