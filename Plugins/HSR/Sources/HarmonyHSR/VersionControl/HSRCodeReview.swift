/// One of the account's code reviews, as a script reads it
/// (docs/REVIEW.md, Requesting a review).
public struct HSRCodeReview: Codable, Sendable, Hashable {
  public var id: String
  public var reference: HSRChangeReference
  /// The revision reviewed; nil until Harmony has the change.
  public var revision: String?
  public var title: String
  /// `requested`, `reviewing`, `judging`, `publishing`, `published` or `failed`.
  public var state: String
  /// The decision, once there is one.
  public var decision: HSRReviewDecision?
  /// What the adapter did with it, once published.
  public var publication: HSRReviewPublication?
  /// The review's Work sessions: conversation ids, reviewers first.
  public var sessions: [String]
  /// Why it waits; nil when it does not.
  public var waiting: String?
  /// Why it failed; nil unless it did.
  public var failure: String?

  public init(
    id: String, reference: HSRChangeReference, revision: String?, title: String, state: String,
    decision: HSRReviewDecision?, publication: HSRReviewPublication?, sessions: [String], waiting: String?,
    failure: String?
  ) {
    self.id = id
    self.reference = reference
    self.revision = revision
    self.title = title
    self.state = state
    self.decision = decision
    self.publication = publication
    self.sessions = sessions
    self.waiting = waiting
    self.failure = failure
  }
}
