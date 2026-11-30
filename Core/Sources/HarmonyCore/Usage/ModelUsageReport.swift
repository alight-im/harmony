import Foundation

/// Sums of a set of model requests (docs/USAGE.md, Reports).
public struct ModelUsageTotals: Codable, Sendable, Equatable {
  public var calls: Int64 = 0
  public var failed: Int64 = 0
  public var inputTokens: Int64 = 0
  public var cacheReadTokens: Int64 = 0
  public var cacheWriteTokens: Int64 = 0
  public var outputTokens: Int64 = 0
  public var reasoningTokens: Int64 = 0
  public var costMicros: Int64 = 0
  /// Requests that read less of the cache than they could (`miss` or `partial`).
  public var misses: Int64 = 0
  /// Input tokens those requests sent again that a hit would have read.
  public var missedTokens: Int64 = 0
  public var durationMs: Int64 = 0
  /// Percentage points of each usage window (`5h`, `7d`, …) these requests
  /// used, summed over logins (``ModelUsageReport/windowSpend``).
  public var windowPoints: [String: Double] = [:]

  public init() {}

  /// Every input token, cached or not.
  public var promptTokens: Int64 { inputTokens + cacheReadTokens + cacheWriteTokens }
  /// The share of input tokens read from the cache.
  public var cacheReadShare: Double {
    promptTokens == 0 ? 0 : Double(cacheReadTokens) / Double(promptTokens)
  }

  public mutating func add(_ record: ModelUsageRecord) {
    calls += 1
    if record.status != .ok { failed += 1 }
    inputTokens += record.inputTokens
    cacheReadTokens += record.cacheReadTokens
    cacheWriteTokens += record.cacheWriteTokens
    outputTokens += record.outputTokens
    reasoningTokens += record.reasoningTokens
    costMicros += record.costMicros
    if record.cacheOutcome == .miss || record.cacheOutcome == .partial { misses += 1 }
    missedTokens += record.missedTokens
    durationMs += record.durationMs
  }
}

/// What a report groups requests by.
public enum ModelUsageGrouping: String, Codable, Sendable, CaseIterable {
  /// `reply`, `work`, `memory/mine`, …
  case purpose
  case model
  case provider
  case login
  case conversation
  case reply
  /// UTC day.
  case day
  /// UTC hour.
  case hour
  /// The cache outcome.
  case outcome
  /// The cache miss cause; requests without one are `none`.
  case cause

  /// The group `record` falls in.
  public func key(of record: ModelUsageRecord) -> String {
    switch self {
    case .purpose: record.job.map { "\(record.purpose.rawValue)/\($0)" } ?? record.purpose.rawValue
    case .model: "\(record.provider)/\(record.model)"
    case .provider: record.provider
    case .login: record.login ?? "none"
    case .conversation: record.conversation ?? "none"
    case .reply: record.reply ?? "none"
    case .day: String(Self.instant(record.at).prefix(10))
    case .hour: String(Self.instant(record.at).prefix(13)) + ":00Z"
    case .outcome: record.cacheOutcome.rawValue
    case .cause: record.cacheCause?.rawValue ?? "none"
    }
  }

  private static func instant(_ milliseconds: Int64) -> String {
    Date(timeIntervalSince1970: Double(milliseconds) / 1000).ISO8601Format()
  }
}

/// One group of a report.
public struct ModelUsageGroup: Codable, Sendable, Equatable {
  public var key: String
  public var totals: ModelUsageTotals

  public init(key: String, totals: ModelUsageTotals) {
    self.key = key
    self.totals = totals
  }
}

/// How far one login's usage window moved over a report's requests.
public struct ModelUsageWindowSpend: Codable, Sendable, Equatable {
  public var login: String
  public var window: String
  /// The window's use reported with the first and the last request.
  public var first: Double
  public var last: Double
  /// Percentage points used over the period, window resets included.
  public var spent: Double
  /// How many responses reported the window.
  public var samples: Int

  public init(login: String, window: String, first: Double, last: Double, spent: Double, samples: Int) {
    self.login = login
    self.window = window
    self.first = first
    self.last = last
    self.spent = spent
    self.samples = samples
  }
}

/// A usage report over a set of model requests: totals, groups by cost,
/// cache misses by cause, each login's usage windows and the costliest
/// requests (docs/USAGE.md, Reports).
public struct ModelUsageReport: Codable, Sendable, Equatable {
  public var grouping: ModelUsageGrouping
  /// The first and last request's start, in milliseconds since 1970.
  public var from: Int64?
  public var to: Int64?
  public var totals: ModelUsageTotals
  /// By ``grouping``, costliest first.
  public var groups: [ModelUsageGroup]
  /// Misses and partial hits by cause, most missed tokens first.
  public var causes: [ModelUsageGroup]
  public var windows: [ModelUsageWindowSpend]
  /// The costliest requests, costliest first.
  public var topCalls: [ModelUsageRecord]

  public init(records: [ModelUsageRecord], grouping: ModelUsageGrouping, topCalls: Int = 10) {
    let ordered = records.sorted { ($0.at, $0.call) < ($1.at, $1.call) }
    let (windows, points) = Self.windowSpend(ordered)
    var totals = ModelUsageTotals()
    var groups: [String: ModelUsageTotals] = [:]
    var causes: [String: ModelUsageTotals] = [:]
    for record in ordered {
      let share = points[record.call] ?? [:]
      totals.add(record)
      totals.windowPoints.merge(share, uniquingKeysWith: +)
      let key = grouping.key(of: record)
      groups[key, default: ModelUsageTotals()].add(record)
      groups[key]?.windowPoints.merge(share, uniquingKeysWith: +)
      if let cause = record.cacheCause {
        causes[cause.rawValue, default: ModelUsageTotals()].add(record)
        causes[cause.rawValue]?.windowPoints.merge(share, uniquingKeysWith: +)
      }
    }
    self.grouping = grouping
    from = ordered.first?.at
    to = ordered.last?.at
    self.totals = totals
    self.groups = groups.map { ModelUsageGroup(key: $0.key, totals: $0.value) }.sorted {
      ($0.totals.costMicros, $0.totals.promptTokens, $0.key) > ($1.totals.costMicros, $1.totals.promptTokens, $1.key)
    }
    self.causes = causes.map { ModelUsageGroup(key: $0.key, totals: $0.value) }.sorted {
      ($0.totals.missedTokens, $0.key) > ($1.totals.missedTokens, $1.key)
    }
    self.windows = windows
    self.topCalls = Array(ordered.sorted { ($0.costMicros, $0.promptTokens) > ($1.costMicros, $1.promptTokens) }
      .prefix(max(0, topCalls)))
  }

  /// Each login's windows over `ordered`, and the percentage points each
  /// request used of each window.
  ///
  /// A response reports a window's use at the time it was answered. The
  /// points it moved until the next response that reports it are shared
  /// among that response's request and the ones until the next, weighted by
  /// cost (or tokens, for unpriced requests). A window that started over
  /// counts its new use from zero.
  static func windowSpend(_ ordered: [ModelUsageRecord]) -> ([ModelUsageWindowSpend], [String: [String: Double]]) {
    var spends: [ModelUsageWindowSpend] = []
    var points: [String: [String: Double]] = [:]
    let byLogin = Dictionary(grouping: ordered.filter { $0.login != nil }, by: { $0.login ?? "" })
    for (login, calls) in byLogin.sorted(by: { $0.key < $1.key }) {
      let names = Set(calls.flatMap { ($0.windows ?? []).map(\.name) })
      for name in names.sorted() {
        let samples = calls.indices.compactMap { index in
          calls[index].windows?.first(where: { $0.name == name }).map { (index, $0) }
        }
        guard let first = samples.first, let last = samples.last else { continue }
        var spent = 0.0
        for (earlier, later) in zip(samples, samples.dropFirst()) {
          let started = later.1.resets != nil && earlier.1.resets != nil && later.1.resets != earlier.1.resets
          let moved = started ? later.1.used : later.1.used - earlier.1.used
          guard moved > 0 else { continue }
          spent += moved
          let interval = calls[earlier.0..<later.0]
          let weights = interval.map { Double(max($0.costMicros, 0)) }
          let total = weights.reduce(0, +)
          let fallback = interval.map { Double($0.promptTokens + $0.outputTokens) }
          let fallbackTotal = fallback.reduce(0, +)
          for (offset, call) in interval.enumerated() {
            let share =
              total > 0
              ? weights[offset] / total
              : fallbackTotal > 0 ? fallback[offset] / fallbackTotal : 1 / Double(interval.count)
            points[call.call, default: [:]][name, default: 0] += moved * share
          }
        }
        spends.append(
          ModelUsageWindowSpend(
            login: login, window: name, first: first.1.used, last: last.1.used, spent: spent, samples: samples.count))
      }
    }
    return (spends, points)
  }
}
