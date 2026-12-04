import KwiftDB

/// The parts models play in a linked app's features, as its profile names
/// them (docs/LINKED_APPS.md).
public enum LinkedAppParts {
  public static let reviewers = "reviewers"
  public static let finalReviewer = "final"
}

/// `harmony-linked-app-save`'s arguments: everything a person sets in
/// Harmony for one linked app.
public struct LinkedAppSave: Codable, Sendable, Equatable {
  public var app: String
  public var usageShare: Int64
  public var picks: [LinkedModelPick]
  public var folder: String?
  public var at: Int64

  public init(app: String, usageShare: Int64, picks: [LinkedModelPick], folder: String?, at: Int64) {
    self.app = app
    self.usageShare = usageShare
    self.picks = picks
    self.folder = folder
    self.at = at
  }
}

/// `harmony-linked-app-reviews`'s arguments.
public struct LinkedAppReviewsRequest: Codable, Sendable, Equatable {
  public var app: String

  public init(app: String) { self.app = app }
}

/// `harmony-linked-app-save` (docs/LINKED_APPS.md, Settings).
enum LinkedAppMutations {
  /// The most picks a person keeps for one app, and models in one pick.
  static let mostPicks = 100
  static let mostModels = 5

  static let save = MutationFunction(name: HarmonyMutationName.linkedAppSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(LinkedAppSave.self, from: arguments)
    guard LinkedAppQueries.isAppID(save.app) else { throw FunctionFailure.refused("invalid app") }
    guard LinkedAppSettingsRecord.usageShares.contains(save.usageShare) else {
      throw FunctionFailure.refused("the usage share is 0 to 100 percent")
    }
    guard save.picks.count <= mostPicks else { throw FunctionFailure.refused("too many model picks") }
    var seen: Set<String> = []
    for pick in save.picks {
      guard !pick.feature.isEmpty, pick.feature.count <= 64, !pick.part.isEmpty, pick.part.count <= 64 else {
        throw FunctionFailure.refused("a pick names a feature and a part")
      }
      guard seen.insert("\(pick.feature)/\(pick.part)").inserted else {
        throw FunctionFailure.refused("\(pick.feature) has two picks for \(pick.part)")
      }
      guard (1...mostModels).contains(pick.models.count) else {
        throw FunctionFailure.refused("a pick has one to five models; remove it to let Harmony choose")
      }
      for choice in pick.models {
        guard !choice.model.provider.isEmpty, !choice.model.model.isEmpty else {
          throw FunctionFailure.refused("every pick needs a model")
        }
      }
    }
    let rows = HarmonyRows(run)
    if let folder = save.folder {
      try Check.id(folder, "Work folder")
      guard try await rows.find(WorkFolderRecord.Key(owner: owner, folder: folder)) != nil else {
        throw FunctionFailure.refused("no such Work folder")
      }
    }
    try await rows.save(LinkedAppSettingsRecord(
      owner: owner, app: save.app, usageShare: save.usageShare, picks: save.picks, folder: save.folder, updated: save.at))
    return .null
  }
}

/// `harmony-linked-apps` and `harmony-linked-app-reviews`.
enum LinkedAppQueries {
  static var all: [QueryFunction] { [settings, reviews, usage] }

  /// What one linked app used of the caller's limits, and what it may.
  static let usage = QueryFunction(name: HarmonyQueryName.linkedAppUsage.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let request = try Check.arguments(LinkedAppUsageRequest.self, from: arguments)
    guard isAppID(request.app) else { throw FunctionFailure.refused("invalid app") }
    return try Check.answer(try await LinkedAppUsage.read(owner: owner, app: request.app, at: request.at, rows: HarmonyRows(run)))
  }

  static let listedReviews = 50

  /// An app id as Alight Account writes them.
  static func isAppID(_ text: String) -> Bool {
    text.wholeMatch(of: /[a-z][a-z0-9-]{0,62}[a-z0-9]/) != nil
  }

  /// What the caller set for each linked app they have settings for.
  static let settings = QueryFunction(name: HarmonyQueryName.linkedApps.rawValue) { run, caller, _ in
    let owner = try caller.owner
    return try Check.answer(try await HarmonyRows(run).all(LinkedAppSettingsRecord.self, where: [.equals("owner", owner)]))
  }

  /// The newest reviews one linked app asked for, without their snapshots:
  /// where a person finds them, since they are not chats.
  static let reviews = QueryFunction(name: HarmonyQueryName.linkedAppReviews.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let request = try Check.arguments(LinkedAppReviewsRequest.self, from: arguments)
    guard isAppID(request.app) else { throw FunctionFailure.refused("invalid app") }
    let all = try await HarmonyRows(run).all(CodeReviewRecord.self, where: [.equals("owner", owner), .equals("system", request.app)])
    let asked = all.filter { $0.origin?.actor == request.app }
    return try Check.answer(asked.sorted { ($0.created, $0.review) > ($1.created, $1.review) }.prefix(listedReviews).map(\.summarized))
  }
}
