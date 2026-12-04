@testable import HarmonyCore
import KwiftDB
import Testing

/// What a linked app may ask of Harmony and how Harmony answers it
/// (docs/LINKED_APPS.md): the models a review runs with, the usage share,
/// and what the change is told of each reviewer.
@Suite("Linked apps")
struct LinkedAppTests {
  static let at: Int64 = 1_790_000_000_000
  static let opus = ModelRoute(provider: "anthropic", model: "claude-opus-5-6")
  static let fable = ModelRoute(provider: "anthropic", model: "claude-fable-5-2")
  static let astra = ModelRoute(provider: "openAI", model: "gpt-6.3-astra")
  static let haiku = ModelRoute(provider: "anthropic", model: "claude-haiku-5-5")

  static let providers = [
    ProviderRecord(provider: "anthropic", name: "Anthropic", available: true, models: [
      CatalogModel(model: fable.model, displayName: "Claude Fable 5.2", reasoningEfforts: ["low", "high", "max"],
        qualities: ModelQualities(codeReview: 95, reasoning: 100, speed: 30, usesTools: true)),
      CatalogModel(model: opus.model, displayName: "Claude Opus 5.6", reasoningEfforts: ["low", "high"],
        qualities: ModelQualities(codeReview: 100, reasoning: 92, speed: 40, usesTools: true)),
      CatalogModel(model: haiku.model, displayName: "Claude Haiku 5.5",
        qualities: ModelQualities(codeReview: 55, reasoning: 50, speed: 95, usesTools: true)),
      CatalogModel(model: "claude-unrated", displayName: "Unrated"),
    ]),
    ProviderRecord(provider: "openAI", name: "OpenAI", available: true, models: [
      CatalogModel(model: astra.model, displayName: "GPT-6.3 Astra", reasoningEfforts: ["high"],
        qualities: ModelQualities(codeReview: 88, reasoning: 90, speed: 40, usesTools: true)),
    ]),
    ProviderRecord(provider: "google", name: "Google", available: false, models: [
      CatalogModel(model: "gemini-9", displayName: "Gemini 9",
        qualities: ModelQualities(codeReview: 200, reasoning: 200, speed: 200, usesTools: true)),
    ]),
  ]

  static func choose(
    reviewers: [ReviewerChoice]? = nil, final: ReviewerChoice? = nil, writer: String? = nil, sensitive: Bool = false,
    avoidWriter: Bool = true, providers: [ProviderRecord] = providers
  ) -> ReviewModelSelection.Selection? {
    ReviewModelSelection.choose(
      from: ReviewModelSelection.candidates(in: providers), reviewers: reviewers, final: final, writer: writer,
      sensitive: sensitive, avoidWriter: avoidWriter)
  }

  // MARK: Choosing models

  @Test func theBestCodeReviewerReadsAChangeNobodyNamedAWriterFor() throws {
    let chosen = try #require(Self.choose())
    #expect(chosen.reviewers.map(\.model) == [Self.opus])
    #expect(chosen.final.model == Self.opus)
    // The final review thinks as hard as its model can.
    #expect(chosen.final.thinking == "high")
  }

  @Test func theModelThatWroteTheChangeDoesNotReviewIt() throws {
    let byOpus = try #require(Self.choose(writer: "claude-opus-5-6"))
    #expect(byOpus.reviewers.map(\.model) == [Self.fable])
    #expect(byOpus.final.model == Self.fable)
    let byName = try #require(Self.choose(writer: "Claude Opus 5.6"))
    #expect(byName.final.model == Self.fable)
    let prefixed = try #require(Self.choose(writer: "anthropic/claude-opus-5-6"))
    #expect(prefixed.final.model == Self.fable)
    let byFable = try #require(Self.choose(writer: "claude-fable-5-2", sensitive: true))
    #expect(byFable.reviewers.map(\.model) == [Self.opus])
    #expect(byFable.final.model == Self.opus)
    // A writer Harmony does not know changes nothing.
    #expect(try #require(Self.choose(writer: "some-other-model")).final.model == Self.opus)
  }

  @Test func aSecuritySensitiveChangeGetsTheStrongestReasonerLast() throws {
    let chosen = try #require(Self.choose(sensitive: true))
    #expect(chosen.reviewers.map(\.model) == [Self.opus])
    #expect(chosen.final.model == Self.fable)
    #expect(chosen.final.thinking == "max")
    // Without Fable, the next strongest the person has.
    let withoutFable = Self.providers.map { provider in
      var provider = provider
      provider.models.removeAll { $0.model == Self.fable.model }
      return provider
    }
    #expect(try #require(Self.choose(sensitive: true, providers: withoutFable)).final.model == Self.opus)
    #expect(try #require(Self.choose(writer: "claude-opus-5-6", sensitive: true, providers: withoutFable)).final.model == Self.astra)
  }

  @Test func whatThePersonPickedAlwaysWins() throws {
    let picked = [ReviewerChoice(model: Self.haiku), ReviewerChoice(model: Self.opus, thinking: "low")]
    let chosen = try #require(Self.choose(
      reviewers: picked, final: ReviewerChoice(model: Self.opus), writer: "claude-opus-5-6", sensitive: true))
    #expect(chosen.reviewers == picked)
    #expect(chosen.final == ReviewerChoice(model: Self.opus))
    // A part they did not pick is still chosen for them.
    let half = try #require(Self.choose(reviewers: picked, writer: "claude-opus-5-6"))
    #expect(half.final.model == Self.fable)
  }

  @Test func theWriterReviewsOnlyWhenNoOtherModelCanOrThePersonAllowsIt() throws {
    let onlyOpus = [ProviderRecord(provider: "anthropic", name: "Anthropic", available: true, models: [Self.providers[0].models[1]])]
    #expect(try #require(Self.choose(writer: "claude-opus-5-6", providers: onlyOpus)).final.model == Self.opus)
    #expect(try #require(Self.choose(writer: "claude-opus-5-6", avoidWriter: false)).final.model == Self.opus)
  }

  @Test func noRatedModelMeansNoAutomaticChoice() {
    let unrated = [ProviderRecord(provider: "anthropic", name: "Anthropic", available: true, models: [Self.providers[0].models[3]])]
    #expect(Self.choose(providers: unrated) == nil)
    #expect(Self.choose(providers: []) == nil)
    // Hand picks need no rating.
    #expect(Self.choose(reviewers: [ReviewerChoice(model: Self.haiku)], final: ReviewerChoice(model: Self.haiku), providers: []) != nil)
  }

  // MARK: Usage share

  @Test func anAppIsRefusedOnceItsPartOfAWindowReachesItsShare() {
    let half = LinkedAppBudget.Window(name: "5h", used: 60, appWeight: 500, totalWeight: 1_000)
    #expect(half.appUsed == 30)
    #expect(LinkedAppBudget(share: 31, windows: [half]).refusal(app: "cairn") == nil)
    #expect(LinkedAppBudget(share: 30, windows: [half]).refusal(app: "cairn")
      == "usage-limit: cairn has used 30% of your 5h limit, and may use 30%")
    // The fullest window decides.
    let week = LinkedAppBudget.Window(name: "7d", used: 90, appWeight: 900, totalWeight: 1_000)
    #expect(LinkedAppBudget(share: 50, windows: [half, week]).refusal(app: "cairn")
      == "usage-limit: cairn has used 81% of your 7d limit, and may use 50%")
    // Nothing of the app's ran: nothing to refuse, however full the window.
    let others = LinkedAppBudget.Window(name: "5h", used: 100, appWeight: 0, totalWeight: 1_000)
    #expect(LinkedAppBudget(share: 1, windows: [others]).refusal(app: "cairn") == nil)
    #expect(LinkedAppBudget(share: 25, windows: []).refusal(app: "cairn") == nil)
    #expect(LinkedAppBudget(share: 0, windows: []).refusal(app: "cairn")?.hasPrefix("usage-limit: ") == true)
  }

  // MARK: What a change is told of each reviewer

  @Test func aReviewerThatDidNotReviewIsToldAsThat() {
    let session = ReviewSession(conversation: "c1", role: .reviewer, number: 1, model: Self.opus)
    let reviewed = ReviewerOutcome(ReviewerReport(session: session, answer: ReviewAnswer(verdict: .approve, summary: "Fine.", findings: [])))
    #expect(reviewed.state == .reviewed)
    #expect(reviewed.findings == 0)
    #expect(reviewed.model == "anthropic/claude-opus-5-6")
    let refused = ReviewerOutcome(ReviewerReport(session: session, missing: "Its review could not be read: no review element"))
    #expect(refused.state == .noReview)
    #expect(refused.findings == nil)
    #expect(refused.reason == "Its review could not be read: no review element")
    let limited = ReviewerOutcome(ReviewerReport(session: session, missing: "It failed: You have hit your usage limit."))
    #expect(limited.state == .outOfUsage)
    #expect(ReviewerOutcome(ReviewerReport(session: session, missing: "It failed: HTTP 429")).state == .outOfUsage)
    #expect(ReviewerOutcome(ReviewerReport(session: session, missing: "It failed: the computer went away")).state == .failed)
  }

  // MARK: The review hook over a link

  static func grant(scopes: [String] = ["harmony:hooks.review"], actor: String = "cairn") -> HookGrant {
    HookGrant(
      owner: "ada", actor: actor, subject: "u-ada", organization: "o-1", seat: "s-1", scopes: scopes,
      resource: "arn:alight:\(actor):o-1:repository/tessera", callbackOrigins: ["https://cairn.example"], token: "t-1")
  }

  static func request(_ review: String, writer: String? = nil, sensitive: [String]? = nil) -> HookReviewRequest {
    HookReviewRequest(
      hook: "hook-\(review)", review: review, system: "cairn", repository: "tessera", change: "512", revision: "3",
      callback: HookCallback(url: "https://cairn.example/v1/hooks/\(review)", capability: "capability"), at: at,
      writer: writer, sensitive: sensitive)
  }

  static func seed(_ harness: SyncHarness) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for provider in providers { try await rows.save(provider) }
      try await rows.save(WorkFolderRecord(owner: "ada", folder: "w", path: "/Users/ada/tessera", device: "mac"))
      try await rows.save(ReviewSettingsRecord(
        owner: "ada", reviewers: [ReviewerChoice(model: haiku)], judge: ReviewerChoice(model: haiku), folder: "w", updated: at))
    }
  }

  static func ask(_ harness: SyncHarness, _ grant: HookGrant, _ request: HookReviewRequest) async throws -> SyncMutationOutcome? {
    let replica = try await harness.replica(credentials: try ValueEncoder().encode(grant))
    let number = try await replica.mutate(name: HarmonyMutationName.hookReview.rawValue, arguments: try ValueEncoder().encode(request))
    return SyncHarness.outcome(number, in: try await harness.sync(replica))
  }

  @Test("only a Cairn review delegation for the same organization and repository starts a review", .timeLimit(.minutes(1)))
  func tokens() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let request = Self.request("r1")
    let invalidScopes: [[String]] = [
      [], ["harmony:link.models"], ["cairn:repos.manage"], ["harmony:hooks.review", "cairn:repos.manage"],
    ]
    for scopes in invalidScopes {
      let result = try await Self.ask(harness, Self.grant(scopes: scopes), request)
      #expect(result == .failure("hook-scope: a review requires only harmony:hooks.review"))
    }

    let noAuthority = SyncMutationOutcome.failure("hook-scope: a review requires a Cairn delegation through an organization seat")
    var other = request
    other.system = "other"
    #expect(try await Self.ask(harness, Self.grant(actor: "other"), other) == noAuthority)
    var noSeat = Self.grant()
    noSeat.seat = nil
    #expect(try await Self.ask(harness, noSeat, request) == noAuthority)
    var personal = Self.grant()
    personal.organization = nil
    personal.resource = "arn:alight:cairn::repository/tessera"
    #expect(try await Self.ask(harness, personal, request) == noAuthority)

    var wrongRepository = request
    wrongRepository.repository = "other"
    let mismatched = try await Self.ask(harness, Self.grant(), wrongRepository)
    #expect(mismatched == .failure("hook-scope: the token is for arn:alight:cairn:o-1:repository/tessera, not repository other"))
    var wrongOrigin = request
    wrongOrigin.callback.url = "https://other.example/review"
    let callback = try await Self.ask(harness, Self.grant(), wrongOrigin)
    #expect(callback == .failure("hook-callback: https://other.example/review is not one of cairn's registered origins"))
    #expect(try await harness.find(CodeReviewRecord.Key(owner: "ada", review: "r1")) == nil)
    await harness.close()
  }

  @Test("a review runs with models chosen for the change, and the person's picks win", .timeLimit(.minutes(1)))
  func reviews() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let started = try await Self.ask(harness, Self.grant(), Self.request("r1", writer: "claude-opus-5-6", sensitive: ["Sources/Auth/Token.swift"]))
    guard case .value? = started else {
      Issue.record("the review did not start: \(String(describing: started))")
      return
    }
    let first = try #require(try await harness.find(CodeReviewRecord.Key(owner: "ada", review: "r1")))
    // Code Review's own models are not a linked app's: these were chosen.
    #expect(first.reviewers.map(\.model) == [Self.fable])
    #expect(first.judge.model == Self.fable)
    #expect(first.folder == "w")
    #expect(first.origin?.actor == "cairn")
    #expect(first.origin?.organization == "o-1")
    #expect(first.origin?.seat == "s-1")
    #expect(first.origin?.writer == "claude-opus-5-6")
    #expect(first.origin?.sensitive == ["Sources/Auth/Token.swift"])

    let ada = try await harness.replica("ada")
    let picks = [
      LinkedModelPick(feature: "review", part: "reviewers", models: [ReviewerChoice(model: Self.astra), ReviewerChoice(model: Self.opus)]),
      LinkedModelPick(feature: "review", part: "final", models: [ReviewerChoice(model: Self.opus, thinking: "low")]),
    ]
    let saved = try await ada.mutate(name: HarmonyMutationName.linkedAppSave.rawValue, arguments: try ValueEncoder().encode(
      LinkedAppSave(app: "cairn", usageShare: 40, picks: picks, folder: nil, at: Self.at)))
    let tooMany = try await ada.mutate(name: HarmonyMutationName.linkedAppSave.rawValue, arguments: try ValueEncoder().encode(
      LinkedAppSave(app: "cairn", usageShare: 101, picks: [], folder: nil, at: Self.at)))
    let events = try await harness.sync(ada)
    #expect(SyncHarness.outcome(saved, in: events) == .value(.null))
    #expect(SyncHarness.outcome(tooMany, in: events) == .failure("the usage share is 0 to 100 percent"))
    let (_, settings) = try await harness.subscribe(ada, .linkedApps)
    let read = try ValueDecoder().decode([LinkedAppSettingsRecord].self, from: try #require(settings))
    #expect(read == [LinkedAppSettingsRecord(owner: "ada", app: "cairn", usageShare: 40, picks: picks, updated: Self.at)])

    let second = try await Self.ask(harness, Self.grant(), Self.request("r2", writer: "claude-opus-5-6"))
    guard case .value? = second else {
      Issue.record("the second review did not start: \(String(describing: second))")
      return
    }
    let picked = try #require(try await harness.find(CodeReviewRecord.Key(owner: "ada", review: "r2")))
    #expect(picked.reviewers.map(\.model) == [Self.astra, Self.opus])
    #expect(picked.judge == ReviewerChoice(model: Self.opus, thinking: "low"))

    // The app's reviews are found under the app.
    let (_, listed) = try await harness.subscribe(ada, .linkedAppReviews, try ValueEncoder().encode(LinkedAppReviewsRequest(app: "cairn")))
    #expect(try ValueDecoder().decode([CodeReviewRecord].self, from: try #require(listed)).map(\.review).sorted() == ["r1", "r2"])

    // A share of nothing refuses at once, with the reason.
    let none = try await ada.mutate(name: HarmonyMutationName.linkedAppSave.rawValue, arguments: try ValueEncoder().encode(
      LinkedAppSave(app: "cairn", usageShare: 0, picks: [], folder: nil, at: Self.at)))
    #expect(SyncHarness.outcome(none, in: try await harness.sync(ada)) == .value(.null))
    let refused = try await Self.ask(harness, Self.grant(), Self.request("r3"))
    guard case .failure(let reason)? = refused else {
      Issue.record("a share of nothing started a review")
      return
    }
    #expect(reason.hasPrefix("usage-limit: "))
    await harness.close()
  }

  @Test("an app's part of each usage window is its share of what ran in it", .timeLimit(.minutes(1)))
  func usage() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let hour: Int64 = 3_600_000
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(ModelLoginRecord(
        owner: "ada", login: "l1", provider: .claude, email: "ada@example.com", order: 1, access: "", refresh: "", expires: 0,
        windows: [LoginUsageWindow(name: "5h", used: 80, resets: Self.at + hour, minutes: 300)], created: Self.at, updated: Self.at))
      var review = CodeReviewRecord(
        owner: "ada", review: "r1", reference: ChangeReference(system: "cairn", repository: "tessera", change: "512"),
        settings: ReviewSettingsRecord(owner: "ada", reviewers: [ReviewerChoice(model: Self.opus)], judge: ReviewerChoice(model: Self.opus), folder: "w", updated: Self.at),
        folder: "w", at: Self.at - hour)
      review.origin = HookOrigin(hook: "h1", actor: "cairn", subject: "u-ada", organization: nil, seat: nil)
      review.sessions = [ReviewSession(conversation: "c-review", role: .reviewer, number: 1, model: Self.opus)]
      try await rows.save(review)
      // In the window: a quarter of the cost is the review's.
      try await rows.save(ModelUsageRecord(
        owner: "ada", call: "u1", at: Self.at - hour, purpose: .reply, conversation: "c-review", provider: "anthropic",
        model: Self.opus.model, login: "l1", inputTokens: 1_000, outputTokens: 100, costMicros: 250))
      try await rows.save(ModelUsageRecord(
        owner: "ada", call: "u2", at: Self.at - hour, purpose: .reply, conversation: "c-chat", provider: "anthropic",
        model: Self.opus.model, login: "l1", inputTokens: 3_000, outputTokens: 300, costMicros: 750))
      // Before the window began: counted for neither.
      try await rows.save(ModelUsageRecord(
        owner: "ada", call: "u0", at: Self.at - 5 * hour, purpose: .reply, conversation: "c-review", provider: "anthropic",
        model: Self.opus.model, login: "l1", inputTokens: 9_000, outputTokens: 900, costMicros: 9_000))
    }
    let read = try await harness.server.change { run in
      try await LinkedAppUsage.read(owner: "ada", app: "cairn", at: Self.at, rows: HarmonyRows(run))
    }
    #expect(read.share == LinkedAppSettingsRecord.defaultUsageShare)
    #expect(read.windows.map(\.appUsed) == [20])
    #expect(read.refusal == nil)
    #expect(read.features.map(\.requests) == [1])
    #expect(read.features.map(\.costMicros) == [9_250])

    try await harness.server.change { run in
      try await HarmonyRows(run).save(LinkedAppSettingsRecord(owner: "ada", app: "cairn", usageShare: 20, updated: Self.at))
    }
    let limited = try await harness.server.change { run in
      try await LinkedAppUsage.read(owner: "ada", app: "cairn", at: Self.at, rows: HarmonyRows(run))
    }
    #expect(limited.refusal == "usage-limit: cairn has used 20% of your 5h limit, and may use 20%")
    // Another app's share is its own.
    let other = try await harness.server.change { run in
      try await LinkedAppUsage.read(owner: "ada", app: "maps", at: Self.at, rows: HarmonyRows(run))
    }
    #expect(other.windows.map(\.appUsed) == [0])
    #expect(other.refusal == nil)
    await harness.close()
  }
}
