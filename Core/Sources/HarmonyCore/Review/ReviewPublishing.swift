/// What Harmony hands an adapter's `vcs.publish` (docs/REVIEW.md, Adapters).
public struct ReviewPublishing: Codable, Sendable, Hashable {
  /// The review's id; adapters key what they write by it, so a retried
  /// publish writes nothing twice.
  public var review: String
  public var reference: ChangeReference
  /// The revision the decision is about.
  public var revision: String
  public var decision: ReviewDecision
  /// The titles of the review's sessions, so the system can say where the
  /// reviews are.
  public var sessions: [String]

  public init(review: String, reference: ChangeReference, revision: String, decision: ReviewDecision, sessions: [String]) {
    self.review = review
    self.reference = reference
    self.revision = revision
    self.decision = decision
    self.sessions = sessions
  }
}
