/// One reviewer's review, as read from its session's last answer
/// (docs/REVIEW.md, The pipeline).
public struct ReviewerReport: Codable, Sendable, Hashable {
  public var session: ReviewSession
  /// The review; nil when the reviewer has none.
  public var answer: ReviewAnswer?
  /// Why it has none: it failed, was stopped, or wrote no readable review.
  public var missing: String?

  public init(session: ReviewSession, answer: ReviewAnswer) {
    self.session = session
    self.answer = answer
    self.missing = nil
  }

  public init(session: ReviewSession, missing: String) {
    self.session = session
    self.answer = nil
    self.missing = missing
  }
}
