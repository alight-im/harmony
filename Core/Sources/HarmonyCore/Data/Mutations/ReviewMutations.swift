import KwiftDB

/// `harmony-review-settings-save` and `harmony-review-request`: the code
/// review mutations people and their scripts call (docs/REVIEW.md).
enum ReviewMutations {
  /// The longest repository or change name accepted.
  static let longestName = 512

  static let saveSettings = MutationFunction(name: HarmonyMutationName.reviewSettingsSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(ReviewSettingsSave.self, from: arguments)
    guard ReviewSettingsRecord.reviewerCounts.contains(save.reviewers.count) else {
      throw FunctionFailure.refused("a review has one to five reviewers")
    }
    for choice in save.reviewers + [save.judge] {
      guard !choice.model.provider.isEmpty, !choice.model.model.isEmpty else {
        throw FunctionFailure.refused("every reviewer needs a model")
      }
    }
    let rows = HarmonyRows(run)
    if let folder = save.folder {
      try Check.id(folder, "Work folder")
      guard try await rows.find(WorkFolderRecord.Key(owner: owner, folder: folder)) != nil else {
        throw FunctionFailure.refused("no such Work folder")
      }
    }
    try await rows.save(ReviewSettingsRecord(
      owner: owner, reviewers: save.reviewers, judge: save.judge, folder: save.folder, updated: save.at))
    return .null
  }

  /// Records a `requested` review with the caller's settings, or answers
  /// the review of the same change that is still running.
  static let request = MutationFunction(name: HarmonyMutationName.reviewRequest.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let request = try Check.arguments(ReviewRequest.self, from: arguments)
    try Check.id(request.review, "review")
    let reference = request.reference
    for (name, value) in [("system", reference.system), ("repository", reference.repository), ("change", reference.change)] {
      guard !value.isEmpty, value.count <= longestName else { throw FunctionFailure.refused("invalid \(name)") }
    }
    let rows = HarmonyRows(run)
    let running = try await rows.all(CodeReviewRecord.self, where: [
      .equals("owner", owner), .equals("system", reference.system), .equals("repository", reference.repository),
      .equals("change", reference.change),
    ]).first { !$0.state.isFinal }
    if let running { return .text(running.review) }
    guard try await rows.find(CodeReviewRecord.Key(owner: owner, review: request.review)) == nil else {
      throw FunctionFailure.refused("review already exists")
    }
    let saved = try await rows.find(ReviewSettingsRecord.Key(owner: owner))
    let preferences = try await rows.find(PreferencesRecord.Key(owner: owner))
    guard let settings = saved ?? ReviewSettingsRecord.defaults(owner: owner, preferences: preferences) else {
      throw FunctionFailure.refused("choose the review models in Settings, Code Review, first")
    }
    guard let folder = settings.folder,
      try await rows.find(WorkFolderRecord.Key(owner: owner, folder: folder))?.device != nil
    else { throw FunctionFailure.refused("choose a Work folder on a computer in Settings, Code Review, first") }
    guard try await VersionControlRegistry.system(reference.system, owner: owner, rows: rows) != nil else {
      throw FunctionFailure.refused("no enabled App adapts \(reference.system) for code review")
    }
    try await rows.save(CodeReviewRecord(
      owner: owner, review: request.review, reference: reference, settings: settings, folder: folder, at: request.at))
    return .text(request.review)
  }
}
