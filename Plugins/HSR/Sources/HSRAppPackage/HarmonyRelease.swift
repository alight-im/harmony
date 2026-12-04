#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The release version shared by Harmony and its bundled Apps.
public enum HarmonyRelease {
  /// The supplied date as `year.month.day`, with no leading zeros. A later
  /// release of the same day adds its `patch`: `2026.12.24.1`.
  public static func version(at date: Date = .now, timeZone: TimeZone = .current, patch: Int? = nil) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let day = calendar.dateComponents([.year, .month, .day], from: date)
    let release = "\(day.year ?? 0).\(day.month ?? 0).\(day.day ?? 0)"
    return patch.map { "\(release).\($0)" } ?? release
  }
}
