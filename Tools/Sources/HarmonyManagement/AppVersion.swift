import Foundation
import HSRAppPackage

/// The apps' version, as across the ecosystem: `YY.M.W` for the weekly
/// Thursday release a build belongs to — the two-digit year and the month of
/// that Thursday, and which Thursday of the month it is (1 to 5) — with the
/// build time as the build number.
///
/// A build belongs to the Thursday of its Monday-to-Sunday week, so a week
/// that crosses into a new month belongs to whichever month its Thursday is in.
public struct AppVersion: Equatable, Sendable {
  /// `CFBundleShortVersionString`, such as `26.11.2`.
  public var version: String
  /// `CFBundleVersion`: the build time as `yyyyMMddHHmm`.
  public var build: String

  public init(date: Date = .now, timeZone: TimeZone = .current) {
    version = HarmonyRelease.version(at: date, timeZone: timeZone)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let now = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    build = String(
      format: "%04d%02d%02d%02d%02d", now.year ?? 0, now.month ?? 0, now.day ?? 0, now.hour ?? 0, now.minute ?? 0)
  }
}
