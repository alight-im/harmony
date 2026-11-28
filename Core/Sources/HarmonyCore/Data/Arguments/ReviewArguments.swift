/// `harmony-review-settings-save`'s arguments (docs/REVIEW.md, Settings).
public struct ReviewSettingsSave: Codable, Sendable, Equatable {
  public var reviewers: [ReviewerChoice]
  public var judge: ReviewerChoice
  /// A Work folder of the caller's (`work_folders.folder`); nil for none.
  public var folder: String?
  public var at: Int64

  public init(reviewers: [ReviewerChoice], judge: ReviewerChoice, folder: String?, at: Int64) {
    self.reviewers = reviewers
    self.judge = judge
    self.folder = folder
    self.at = at
  }
}

/// `harmony-review-request`'s arguments (docs/REVIEW.md, Requesting a review).
public struct ReviewRequest: Codable, Sendable, Equatable {
  /// The new review's id (lowercase UUID text).
  public var review: String
  public var reference: ChangeReference
  public var at: Int64

  public init(review: String, reference: ChangeReference, at: Int64) {
    self.review = review
    self.reference = reference
    self.at = at
  }
}

/// Names one code review, in a query.
public struct ReviewTarget: Codable, Sendable, Equatable {
  public var review: String

  public init(review: String) { self.review = review }
}
