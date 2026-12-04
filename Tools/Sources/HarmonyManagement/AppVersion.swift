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

  /// Builds the metadata xtool merges before applying entitlements. Its own planner
  /// supplies the executable and bundle identity. Both iOS build paths share URL
  /// handlers and privacy descriptions from the app's authored property list.
  public func infoPlist(appMetadata: Data) throws -> Data {
    guard let source = try PropertyListSerialization.propertyList(
      from: appMetadata, options: [], format: nil) as? [String: Any]
    else {
      throw ToolError.targetUnavailable(target: "ios", reason: "App metadata must be a property-list dictionary.")
    }
    var metadata = source.filter { key, _ in
      key == "CFBundleURLTypes" || (key.hasPrefix("NS") && key.hasSuffix("UsageDescription"))
    }
    metadata["CFBundleShortVersionString"] = version
    metadata["CFBundleVersion"] = build
    return try PropertyListSerialization.data(fromPropertyList: metadata, format: .xml, options: 0)
  }
}
