#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// `aws ce get-cost-and-usage`'s input for an unblended cost summary
/// (`HSRAWS.costSummary`).
struct AWSCostRequest: Encodable, Sendable {
  var start: Date
  var end: Date
  var granularity: AWSCostGranularity
  var byService: Bool

  private enum CodingKeys: String, CodingKey { case timePeriod = "TimePeriod", granularity = "Granularity", metrics = "Metrics", groupBy = "GroupBy" }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(["Start": Self.day(start), "End": Self.day(end)], forKey: .timePeriod)
    try container.encode(granularity, forKey: .granularity)
    try container.encode(["UnblendedCost"], forKey: .metrics)
    if byService { try container.encode([["Type": "DIMENSION", "Key": "SERVICE"]], forKey: .groupBy) }
  }

  /// `YYYY-MM-DD` of `date` in UTC.
  /// `2026-11-29`: the UTC day Cost Explorer takes.
  static func day(_ date: Date) -> String {
    date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
  }
}

/// Cost Explorer's `GetCostAndUsage` answer, as far as the summary reads it.
struct AWSCostResponse: Decodable, Sendable {
  struct Amount: Decodable, Sendable {
    var amount: String
    var unit: String?
    private enum CodingKeys: String, CodingKey { case amount = "Amount", unit = "Unit" }
  }

  struct Metrics: Decodable, Sendable {
    var unblendedCost: Amount?
    private enum CodingKeys: String, CodingKey { case unblendedCost = "UnblendedCost" }
  }

  struct Group: Decodable, Sendable {
    var keys: [String]?
    var metrics: Metrics?
    private enum CodingKeys: String, CodingKey { case keys = "Keys", metrics = "Metrics" }
  }

  struct Period: Decodable, Sendable {
    var start: String
    var end: String
    private enum CodingKeys: String, CodingKey { case start = "Start", end = "End" }
  }

  struct Result: Decodable, Sendable {
    var timePeriod: Period
    var total: Metrics?
    var groups: [Group]?
    var estimated: Bool?

    private enum CodingKeys: String, CodingKey { case timePeriod = "TimePeriod", total = "Total", groups = "Groups", estimated = "Estimated" }

    var period: HSRAWSCostPeriod {
      let groups = (self.groups ?? []).map {
        HSRAWSCostGroup(key: ($0.keys ?? []).joined(separator: ", "), amount: Double($0.metrics?.unblendedCost?.amount ?? "") ?? 0)
      }
      let total = self.total?.unblendedCost.flatMap { Double($0.amount) } ?? groups.reduce(0) { $0 + $1.amount }
      let unit = self.total?.unblendedCost?.unit ?? self.groups?.first?.metrics?.unblendedCost?.unit ?? "USD"
      return HSRAWSCostPeriod(
        start: timePeriod.start, end: timePeriod.end, total: total, unit: unit, groups: groups, estimated: estimated ?? false)
    }
  }

  var resultsByTime: [Result]?

  private enum CodingKeys: String, CodingKey { case resultsByTime = "ResultsByTime" }
}
