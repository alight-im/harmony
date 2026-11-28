@testable import HarmonyCore
import KwiftDB
import Testing

/// Review settings, the adapters an account has and review requests
/// (docs/REVIEW.md, Adapters, Requesting a review, Settings).
@Suite("Review data")
struct ReviewDataTests {
  static let at: Int64 = 1_790_000_000_000
  static let model = ReviewerChoice(model: ModelRoute(provider: "openAI", model: "gpt-6"), thinking: "high")
  static let change = ChangeReference(system: "cairn", repository: "tessera", change: "512")

  static func mutate(_ replica: Replica, _ name: HarmonyMutationName, _ arguments: some Encodable) async throws -> Number {
    try await replica.mutate(name: name.rawValue, arguments: try ValueEncoder().encode(arguments))
  }

  /// Gives `owner` the Cairn App, adapting `cairn`, and a Work folder on a computer.
  static func seed(_ harness: SyncHarness, owner: String, enabled: Bool = true) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(AppRecord(owner: owner, app: "cairn", name: "Cairn", enabled: enabled, current: "1", updated: at))
      try await rows.save(AppVersionRecord(
        owner: owner, app: "cairn", version: "1", file: "f", size: 1, sha256: "s",
        details: AppDetails(
          name: "Cairn", summary: "", description: "", developer: "", icon: nil, hasUI: false, hasPlugin: true,
          hasHelper: false, functions: [], versionControl: VersionControlDeclaration(system: "cairn", name: "Cairn")),
        uploaded: at))
      try await rows.save(WorkFolderRecord(owner: owner, folder: "w", path: "/Users/ada/tessera", device: "mac"))
    }
  }

  @Test("an enabled App's declaration makes its system reviewable", .timeLimit(.minutes(1)))
  func systems() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness, owner: "ada")
    try await Self.seed(harness, owner: "bob", enabled: false)
    let systems = try await harness.server.change { run in
      (try await VersionControlRegistry.systems(owner: "ada", rows: HarmonyRows(run)),
       try await VersionControlRegistry.systems(owner: "bob", rows: HarmonyRows(run)))
    }
    #expect(systems.0 == [VersionControlSystem(system: "cairn", name: "Cairn", app: "cairn", appName: "Cairn")])
    #expect(systems.1.isEmpty)
    await harness.close()
  }

  @Test("a request needs settings, a folder and an adapter, and a running review answers itself", .timeLimit(.minutes(1)))
  func requests() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let noSettings = try await Self.mutate(replica, .reviewRequest, ReviewRequest(review: "r0", reference: Self.change, at: Self.at))
    var events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(noSettings, in: events) == .failure("choose the review models in Settings, Code Review, first"))

    try await Self.seed(harness, owner: "ada")
    let tooMany = try await Self.mutate(replica, .reviewSettingsSave, ReviewSettingsSave(
      reviewers: Array(repeating: Self.model, count: 6), judge: Self.model, folder: "w", at: Self.at))
    let saved = try await Self.mutate(replica, .reviewSettingsSave, ReviewSettingsSave(
      reviewers: [Self.model, Self.model], judge: Self.model, folder: "w", at: Self.at))
    let unknown = try await Self.mutate(replica, .reviewRequest, ReviewRequest(
      review: "r1", reference: ChangeReference(system: "svn", repository: "x", change: "1"), at: Self.at))
    let first = try await Self.mutate(replica, .reviewRequest, ReviewRequest(review: "r2", reference: Self.change, at: Self.at))
    let again = try await Self.mutate(replica, .reviewRequest, ReviewRequest(review: "r3", reference: Self.change, at: Self.at))
    events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(tooMany, in: events) == .failure("a review has one to five reviewers"))
    #expect(SyncHarness.outcome(saved, in: events) == .value(.null))
    #expect(SyncHarness.outcome(unknown, in: events) == .failure("no enabled App adapts svn for code review"))
    #expect(SyncHarness.outcome(first, in: events) == .value(.text("r2")))
    #expect(SyncHarness.outcome(again, in: events) == .value(.text("r2")))

    let review = try await harness.server.change { run in
      try await HarmonyRows(run).find(CodeReviewRecord.Key(owner: "ada", review: "r2"))
    }
    #expect(review?.state == .requested && review?.folder == "w" && review?.reviewers.count == 2)
    #expect(review?.title == "cairn tessera#512")
    await harness.close()
  }
}
