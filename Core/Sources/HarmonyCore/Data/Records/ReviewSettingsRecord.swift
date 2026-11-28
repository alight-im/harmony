/// One row of `review_settings`: how the account's code reviews run
/// (docs/REVIEW.md, Settings).
public struct ReviewSettingsRecord: Codable, Sendable, Equatable {
  /// The fewest and most reviewers a review has.
  public static let reviewerCounts = 1...5

  public var owner: String
  /// The independent reviewers, one to five; one model may appear twice.
  public var reviewers: [ReviewerChoice]
  /// The final review, which reads every reviewer's and decides.
  public var judge: ReviewerChoice
  /// The Work folder (`work_folders.folder`) review sessions run in; nil
  /// until chosen, when no review can start.
  public var folder: String?
  public var updated: Int64

  public init(owner: String, reviewers: [ReviewerChoice], judge: ReviewerChoice, folder: String?, updated: Int64) {
    self.owner = owner
    self.reviewers = reviewers
    self.judge = judge
    self.folder = folder
    self.updated = updated
  }

  /// The settings an account has before it saves any: its home model once
  /// as the reviewer and once as the final review, and no folder. Nil when
  /// the account has no home model either.
  public static func defaults(owner: String, preferences: PreferencesRecord?) -> ReviewSettingsRecord? {
    guard let home = preferences?.homeModel else { return nil }
    let choice = ReviewerChoice(model: home, thinking: preferences?.homeThinking)
    return ReviewSettingsRecord(owner: owner, reviewers: [choice], judge: choice, folder: nil, updated: 0)
  }
}
