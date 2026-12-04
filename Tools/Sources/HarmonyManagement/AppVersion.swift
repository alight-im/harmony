import Foundation
import HSRAppPackage

/// The apps' version, as across the ecosystem: the date of the build
/// (``HarmonyRelease``), with the build time as the build number.
public struct AppVersion: Equatable, Sendable {
  /// `CFBundleShortVersionString`, such as `2026.12.24`.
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
