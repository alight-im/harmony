import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony usage`: what the account's model requests cost, what for, and
/// why the prompt cache broke (docs/USAGE.md).
struct UsageCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "usage",
    abstract: "Show what model requests cost, what for, and why the cache broke.",
    discussion: """
      Reads the account's model_usage rows (docs/USAGE.md) and reports their tokens, API-price cost, \
      the subscription window points they used, and every cache break with its cause. --calls lists \
      the requests themselves.
      """
  )

  @Option(help: "How far back: 30m, 6h, 7d, 2w, or an ISO 8601 time.")
  var since = "24h"

  @Option(help: "Where to stop: the same forms as --since; default now.")
  var until: String?

  @Option(help: "Group by purpose, model, provider, login, conversation, reply, day, hour, outcome or cause.")
  var by: ModelUsageGrouping = .purpose

  @Option(help: "Only this conversation: an id, the start of one, or a title fragment.")
  var conversation: String?

  @Option(help: "Only requests for this purpose: reply, work, subagent, compaction, title, memory, proxy, other.")
  var purpose: ModelUsagePurpose?

  @Option(help: "How many of the costliest requests to show.")
  var top = 10

  @Flag(help: "List every request, oldest first, instead of a report.")
  var calls = false

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let now = Int64(Date().timeIntervalSince1970 * 1000)
    let from = try Self.time(since, now: now)
    let to = try until.map { try Self.time($0, now: now) }
    let reference = conversation.map { ConversationReference(text: $0) }
    let (records, titles) = try await connection.resolve().connect { connection in
      let conversation = try await reference?.resolve(on: connection).conversation
      var records: [ModelUsageRecord] = []
      var after: String?
      while true {
        let page = try await connection.modelUsage(
          ModelUsageQuery(since: from, until: to, conversation: conversation, after: after)
        ).synced()
        records += page
        guard page.count == ModelUsageQuery.maximumLimit, let last = page.last else { break }
        after = last.call
      }
      let titles = Dictionary(
        try await connection.conversations().synced().map { ($0.conversation, $0.displayTitle) },
        uniquingKeysWith: { first, _ in first })
      return (records, titles)
    }
    let chosen = purpose.map { purpose in records.filter { $0.purpose == purpose } } ?? records
    if calls {
      try output.print(chosen) { chosen.map { Self.line(of: $0, titles: titles) }.joined(separator: "\n") }
      return
    }
    let report = ModelUsageReport(records: chosen, grouping: by, topCalls: top)
    try output.print(report) { Self.text(of: report, titles: titles) }
  }

  // MARK: Text

  static func text(of report: ModelUsageReport, titles: [String: String]) -> String {
    guard let from = report.from, let to = report.to else { return "No model requests in that time." }
    var lines = [
      "\(report.totals.calls) requests, \(from.timestampText) – \(to.timestampText)",
      "  " + summary(of: report.totals),
      "",
      "By \(report.grouping.rawValue):",
    ]
    for group in report.groups {
      let name = report.grouping == .conversation ? label(conversation: group.key, titles: titles) : group.key
      lines.append("  \(name)")
      lines.append("    " + summary(of: group.totals))
    }
    if !report.causes.isEmpty {
      lines += ["", "Cache breaks by cause:"]
      for cause in report.causes {
        lines.append(
          "  \(cause.key): \(cause.totals.calls) breaks, \(tokens(cause.totals.missedTokens)) sent again"
            + points(cause.totals.windowPoints))
      }
    }
    if !report.windows.isEmpty {
      lines += ["", "Windows:"]
      for window in report.windows {
        lines.append(
          "  \(window.login) \(window.window): \(percent(window.first)) → \(percent(window.last)), "
            + "\(percent(window.spent)) used over \(window.samples) responses")
      }
    }
    if !report.topCalls.isEmpty {
      lines += ["", "Costliest requests:"]
      lines += report.topCalls.map { "  " + line(of: $0, titles: titles) }
    }
    return lines.joined(separator: "\n")
  }

  static func summary(of totals: ModelUsageTotals) -> String {
    var parts = [
      "\(totals.calls) calls",
      "\(dollars(totals.costMicros))",
      "fresh \(tokens(totals.inputTokens))",
      "cache read \(tokens(totals.cacheReadTokens)) (\(percent(totals.cacheReadShare * 100)))",
      "cache write \(tokens(totals.cacheWriteTokens))",
      "out \(tokens(totals.outputTokens))",
    ]
    if totals.misses > 0 { parts.append("\(totals.misses) breaks, \(tokens(totals.missedTokens)) sent again") }
    if totals.failed > 0 { parts.append("\(totals.failed) failed") }
    return parts.joined(separator: ", ") + points(totals.windowPoints)
  }

  static func line(of record: ModelUsageRecord, titles: [String: String]) -> String {
    var parts = [
      record.at.timestampText,
      record.job.map { "\(record.purpose.rawValue)/\($0)" } ?? record.purpose.rawValue,
      "\(record.provider)/\(record.model)",
      "r\(record.round)" + (record.attempt > 1 ? ".\(record.attempt)" : ""),
      dollars(record.costMicros),
      "fresh \(tokens(record.inputTokens)) read \(tokens(record.cacheReadTokens)) "
        + "write \(tokens(record.cacheWriteTokens)) out \(tokens(record.outputTokens))",
      record.cacheOutcome.rawValue,
    ]
    if let cause = record.cacheCause {
      parts.append("\(cause.rawValue)" + (record.cacheDetail.map { ": \($0)" } ?? ""))
    }
    if record.status != .ok { parts.append(record.status.rawValue + (record.error.map { ": \($0)" } ?? "")) }
    if let conversation = record.conversation { parts.append(label(conversation: conversation, titles: titles)) }
    return parts.joined(separator: "  ")
  }

  static func label(conversation: String, titles: [String: String]) -> String {
    guard let title = titles[conversation], !title.isEmpty else { return conversation }
    return "\(conversation.prefix(8))  \(title)"
  }

  static func tokens(_ count: Int64) -> String {
    switch count {
    case 1_000_000...: String(format: "%.2fM", Double(count) / 1_000_000)
    case 1_000...: String(format: "%.1fk", Double(count) / 1_000)
    default: "\(count)"
    }
  }

  static func dollars(_ micros: Int64) -> String { String(format: "$%.2f", Double(micros) / 1_000_000) }

  static func percent(_ value: Double) -> String { String(format: "%.1f%%", value) }

  static func points(_ windows: [String: Double]) -> String {
    let used = windows.filter { $0.value >= 0.05 }.sorted { $0.key < $1.key }
    guard !used.isEmpty else { return "" }
    return ", windows " + used.map { "\($0.key) +\(String(format: "%.1f", $0.value))pt" }.joined(separator: " ")
  }

  // MARK: Times

  /// `text` as milliseconds since 1970: an age such as `30m`, `6h`, `7d` or
  /// `2w` before `now`, or an ISO 8601 time.
  static func time(_ text: String, now: Int64) throws -> Int64 {
    let units: [Character: Int64] = ["m": 60_000, "h": 3_600_000, "d": 86_400_000, "w": 604_800_000]
    if let unit = text.last.flatMap({ units[$0] }), let count = Int64(text.dropLast()) {
      return now - count * unit
    }
    do {
      return Int64(try Date(text, strategy: .iso8601).timeIntervalSince1970 * 1000)
    } catch {
      throw ValidationError("\(text) is not an age (30m, 6h, 7d, 2w) or an ISO 8601 time: \(error)")
    }
  }
}

extension ModelUsageGrouping: @retroactive ExpressibleByArgument {}
extension ModelUsagePurpose: @retroactive ExpressibleByArgument {}
