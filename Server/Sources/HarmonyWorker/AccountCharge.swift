import Foundation
import HarmonyCore

/// What one reply costs its account (docs/DATA.md, Accounts: Spend and the
/// plan's windows).
struct AccountCharge: Codable, Sendable, Equatable {
  /// The reply's list price, in micro-dollars.
  var cost: Int64
  /// Whether Harmony served it, so it also counts in the plan's windows.
  var harmonyServed: Bool

  /// `record` with the charge counted at `now`: every charge in `spend`,
  /// a Harmony-served one in both windows too, each window opened by the
  /// first charge after the last one closed.
  func applied(to record: AccountRecord, at now: Int64) -> AccountRecord {
    var record = record
    var spend = record.spend ?? AccountSpend()
    let month = Self.monthStart(of: now)
    if spend.monthStart != month { spend = AccountSpend(monthStart: month, monthUsed: 0, total: spend.total) }
    spend.monthUsed += cost
    spend.total += cost
    record.spend = spend
    if harmonyServed {
      var usage = record.usage ?? AccountUsage()
      (usage.fiveHourStart, usage.fiveHourUsed) = Self.count(
        cost, start: usage.fiveHourStart, used: usage.fiveHourUsed, length: AccountStanding.fiveHours, now: now)
      (usage.weeklyStart, usage.weeklyUsed) = Self.count(
        cost, start: usage.weeklyStart, used: usage.weeklyUsed, length: AccountStanding.week, now: now)
      record.usage = usage
    }
    return record
  }

  private static func count(_ cost: Int64, start: Int64, used: Int64, length: Int64, now: Int64) -> (Int64, Int64) {
    guard start > 0, now < start + length else { return (now, cost) }
    return (start, used + cost)
  }

  /// The start of the calendar month (UTC) `now` falls in, in ms.
  static func monthStart(of now: Int64) -> Int64 {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
    let date = Date(timeIntervalSince1970: Double(now) / 1000)
    let start = calendar.dateInterval(of: .month, for: date)?.start ?? date
    return Int64(start.timeIntervalSince1970 * 1000)
  }
}
