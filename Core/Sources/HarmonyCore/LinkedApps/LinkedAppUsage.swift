import KwiftDB

/// `harmony-linked-app-usage`'s arguments.
public struct LinkedAppUsageRequest: Codable, Sendable, Equatable {
  public var app: String
  public var at: Int64

  public init(app: String, at: Int64) {
    self.app = app
    self.at = at
  }
}

/// What a linked app used of a person's limits (docs/LINKED_APPS.md, Usage):
/// what Harmony records for each app, and what the usage share is checked
/// against.
public struct LinkedAppUsage: Codable, Sendable, Equatable {
  /// One usage window of one of the person's logins.
  public struct Window: Codable, Sendable, Equatable {
    public var login: String
    public var name: String
    /// How much of the window is used by everything, 0 to 100.
    public var used: Double
    /// The part of the window the app used, 0 to 100.
    public var appUsed: Double
    public var resets: Int64?
  }

  /// What one feature of the app used in the last ``days`` days.
  public struct Feature: Codable, Sendable, Equatable {
    public var feature: String
    public var requests: Int
    public var inputTokens: Int64
    public var outputTokens: Int64
    public var costMicros: Int64
  }

  public static let days: Int64 = 7

  public var app: String
  /// The share the person allowed, in percent.
  public var share: Int64
  public var windows: [Window]
  public var features: [Feature]
  /// Why the app may not start more work now; nil when it may.
  public var refusal: String?

  /// Reads the app's usage as it is at `at`.
  ///
  /// The cost is one pass over the person's usage rows of the last ``days``
  /// days, which every window's start is within, and one over their reviews
  /// of the app.
  public static func read(owner: String, app: String, at: Int64, rows: HarmonyRows) async throws -> LinkedAppUsage {
    let share = try await rows.find(LinkedAppSettingsRecord.Key(owner: owner, app: app))?.usageShare ?? LinkedAppSettingsRecord.defaultUsageShare
    let horizon = at - days * 86_400_000
    var spans: [(login: String, window: LoginUsageWindow, start: Int64)] = []
    for login in try await rows.all(ModelLoginRecord.self, where: [.equals("owner", owner)]) {
      for window in login.windows ?? [] {
        var start = horizon
        if let resets = window.resets, let minutes = window.minutes { start = max(horizon, resets - minutes * 60_000) }
        spans.append((login.login, window, start))
      }
    }
    // The conversations the app's work ran in.
    var feature: [String: String] = [:]
    var requests = 0
    let reviews = try await rows.all(CodeReviewRecord.self, where: [.equals("owner", owner), .equals("system", app)])
    for review in reviews where review.origin?.actor == app && review.updated >= horizon {
      if review.created >= horizon { requests += 1 }
      for session in review.sessions { feature[session.conversation] = HookGrant.reviewFeature }
    }

    var total = Array(repeating: Weight(), count: spans.count)
    var mine = Array(repeating: Weight(), count: spans.count)
    var used = Feature(feature: HookGrant.reviewFeature, requests: requests, inputTokens: 0, outputTokens: 0, costMicros: 0)
    // Read once: the features cover the whole of ``days``, and each window
    // counts the part after its own start.
    let calls = try await rows.all(ModelUsageRecord.self, where: [.equals("owner", owner), .compare(Comparison(column: "at", relation: .greaterOrEqual, value: .number(Number(horizon))))])
    for call in calls {
      let isApp = call.conversation.map { feature[$0] != nil } == true
      if isApp, call.at >= horizon {
        used.inputTokens += call.inputTokens
        used.outputTokens += call.outputTokens
        used.costMicros += call.costMicros
      }
      for (index, span) in spans.enumerated() where call.login == span.login && call.at >= span.start {
        total[index].add(call)
        if isApp { mine[index].add(call) }
      }
    }
    var windows: [Window] = []
    var budget: [LinkedAppBudget.Window] = []
    for (index, span) in spans.enumerated() {
      // Cost where the calls carry one, tokens where they do not.
      let priced = total[index].cost > 0
      let part = LinkedAppBudget.Window(
        name: span.window.name, used: span.window.used,
        appWeight: priced ? mine[index].cost : mine[index].tokens, totalWeight: priced ? total[index].cost : total[index].tokens)
      budget.append(part)
      windows.append(Window(login: span.login, name: span.window.name, used: span.window.used, appUsed: part.appUsed, resets: span.window.resets))
    }
    return LinkedAppUsage(
      app: app, share: share, windows: windows, features: requests > 0 || used.inputTokens > 0 ? [used] : [],
      refusal: LinkedAppBudget(share: share, windows: budget).refusal(app: app))
  }

  private struct Weight {
    var cost: Int64 = 0
    var tokens: Int64 = 0

    mutating func add(_ call: ModelUsageRecord) {
      cost += call.costMicros
      tokens += call.inputTokens + call.outputTokens
    }
  }
}
