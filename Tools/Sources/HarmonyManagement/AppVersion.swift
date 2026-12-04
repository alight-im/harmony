import Foundation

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
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 2
    calendar.timeZone = timeZone
    // Monday is 2 in `weekday`; Thursday is three days after the week's Monday.
    let weekday = calendar.component(.weekday, from: date)
    let sinceMonday = (weekday + 5) % 7
    let thursday = calendar.date(byAdding: .day, value: 3 - sinceMonday, to: date) ?? date
    let release = calendar.dateComponents([.year, .month, .day], from: thursday)
    let ordinal = ((release.day ?? 1) - 1) / 7 + 1
    version = "\((release.year ?? 0) % 100).\(release.month ?? 0).\(ordinal)"

    let now = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    build = String(
      format: "%04d%02d%02d%02d%02d", now.year ?? 0, now.month ?? 0, now.day ?? 0, now.hour ?? 0, now.minute ?? 0)
  }

  /// The version and app metadata xtool merges into the iOS app's Info.plist.
  public func infoPlist(bundleIdentifier: String = IOSTarget.bundleIdentifier) throws -> Data {
    let values: [String: Any] = [
      "CFBundleShortVersionString": version, "CFBundleVersion": build,
      "CFBundleURLTypes": [PasskeyCallbackRegistration(bundleIdentifier: bundleIdentifier).propertyList],
      "NSPhotoLibraryAddUsageDescription": "Harmony adds the pictures you download to your photo library.",
      "NSMicrophoneUsageDescription": "Harmony listens while you dictate a message.",
      "NSSpeechRecognitionUsageDescription": "Harmony turns what you dictate into text.",
      "NSCameraUsageDescription": "Harmony takes the photos you attach to a message.",
    ]
    return try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
  }
}
