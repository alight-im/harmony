import KwiftDB

/// The code review queries (docs/REVIEW.md, Data).
enum ReviewQueries {
  static var all: [QueryFunction] { [settings, versionControlSystems, reviews, review, HookQueries.hooks] + LinkedAppQueries.all }

  /// The newest reviews `harmony-code-reviews` answers.
  static let listedReviews = 50

  /// The caller's settings, or nothing before they are saved.
  static let settings = QueryFunction(name: HarmonyQueryName.reviewSettings.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let row = try await HarmonyRows(run).find(ReviewSettingsRecord.Key(owner: owner))
    return try row.map(Check.answer) ?? .null
  }

  /// The systems the caller can review.
  static let versionControlSystems = QueryFunction(name: HarmonyQueryName.versionControlSystems.rawValue) {
    run, caller, _ in
    let owner = try caller.owner
    return try Check.answer(try await VersionControlRegistry.systems(owner: owner, rows: HarmonyRows(run)))
  }

  /// The caller's newest reviews, without their snapshots.
  static let reviews = QueryFunction(name: HarmonyQueryName.codeReviews.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let all = try await HarmonyRows(run).all(CodeReviewRecord.self, where: [.equals("owner", owner)])
    let newest = all.sorted { ($0.created, $0.review) > ($1.created, $1.review) }.prefix(listedReviews)
    return try Check.answer(newest.map(\.summarized))
  }

  /// One review, whole, or nothing.
  static let review = QueryFunction(name: HarmonyQueryName.codeReview.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ReviewTarget.self, from: arguments)
    let row = try await HarmonyRows(run).find(CodeReviewRecord.Key(owner: owner, review: target.review))
    return try row.map(Check.answer) ?? .null
  }
}
