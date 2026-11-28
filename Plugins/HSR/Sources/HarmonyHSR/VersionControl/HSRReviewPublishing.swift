/// What Harmony hands an adapter's `vcs.publish` (docs/REVIEW.md, Adapters).
public struct HSRReviewPublishing: Codable, Sendable, Hashable {
  /// The review's id: key what is written by it, so a retry writes nothing twice.
  public var review: String
  public var reference: HSRChangeReference
  /// The revision the decision is about.
  public var revision: String
  public var decision: HSRReviewDecision
  /// The titles of the review's Work sessions in Harmony.
  public var sessions: [String]

  public init(
    review: String, reference: HSRChangeReference, revision: String, decision: HSRReviewDecision, sessions: [String]
  ) {
    self.review = review
    self.reference = reference
    self.revision = revision
    self.decision = decision
    self.sessions = sessions
  }
}
