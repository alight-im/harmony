import Foundation

/// The release version shared by Harmony and its bundled Apps.
public enum HarmonyRelease {
  /// The supplied date as `year.month.day`, with no leading zeros.
  public static func version(at date: Date = .now, timeZone: TimeZone = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let day = calendar.dateComponents([.year, .month, .day], from: date)
    return "\(day.year ?? 0).\(day.month ?? 0).\(day.day ?? 0)"
  }
}
