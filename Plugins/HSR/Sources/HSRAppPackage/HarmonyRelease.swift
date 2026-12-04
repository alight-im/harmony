import Foundation

/// The weekly release shared by Harmony and its bundled Apps.
public enum HarmonyRelease {
  /// Returns the release for the Thursday of the supplied date's Monday-to-Sunday week.
  public static func version(at date: Date = .now, timeZone: TimeZone = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 2
    calendar.timeZone = timeZone
    // Monday is 2 in `weekday`; Thursday is three days after the week's Monday.
    let weekday = calendar.component(.weekday, from: date)
    let sinceMonday = (weekday + 5) % 7
    let thursday = calendar.date(byAdding: .day, value: 3 - sinceMonday, to: date) ?? date
    let release = calendar.dateComponents([.year, .month, .day], from: thursday)
    let ordinal = ((release.day ?? 1) - 1) / 7 + 1
    return "\((release.year ?? 0) % 100).\(release.month ?? 0).\(ordinal)"

  }
}
