import HarmonyCore

extension HarmonyConnection {
  /// The account's code review settings; nil before they are saved
  /// (docs/REVIEW.md, Settings).
  public nonisolated func reviewSettings() -> LiveQuery<ReviewSettingsRecord?> {
    LiveQuery(connection: self, name: .reviewSettings, arguments: NoArguments())
  }

  /// The version control systems the account can review (docs/REVIEW.md,
  /// Adapters).
  public nonisolated func versionControlSystems() -> LiveQuery<[VersionControlSystem]> {
    LiveQuery(connection: self, name: .versionControlSystems, arguments: NoArguments())
  }

  /// The account's newest code reviews, without their snapshots.
  public nonisolated func codeReviews() -> LiveQuery<[CodeReviewRecord]> {
    LiveQuery(connection: self, name: .codeReviews, arguments: NoArguments())
  }

  /// One code review, whole; nil when there is none.
  public nonisolated func codeReview(_ review: String) -> LiveQuery<CodeReviewRecord?> {
    LiveQuery(connection: self, name: .codeReview, arguments: ReviewTarget(review: review))
  }
}

extension HarmonyConnection {
  /// The hooks other Alight services called for the account, newest first
  /// (docs/HOOKS.md, Control).
  public nonisolated func hooks() -> LiveQuery<[HookSummary]> {
    LiveQuery(connection: self, name: .hooks, arguments: NoArguments())
  }
}
