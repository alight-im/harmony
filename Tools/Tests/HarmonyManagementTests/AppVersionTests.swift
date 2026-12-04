import Foundation
import Testing

@testable import HarmonyManagement

@Suite struct AppVersionTests {
  private func version(_ iso: String) throws -> AppVersion {
    let date = try #require(ISO8601DateFormatter().date(from: iso))
    return AppVersion(date: date, timeZone: try #require(TimeZone(identifier: "UTC")))
  }

  @Test func buildBelongsToItsWeeksThursday() throws {
    // Friday 13 November 2026 is in the week of Thursday 12, November's second Thursday.
    let friday = try version("2026-11-13T18:05:00Z")
    #expect(friday.version == "26.11.2")
    #expect(friday.build == "202611131805")
    // Monday 9 November belongs to the same release.
    #expect(try version("2026-11-09T08:00:00Z").version == "26.11.2")
  }

  @Test func monthCanHaveAFifthRelease() throws {
    // Thursday 29 October 2026 is October's fifth Thursday.
    #expect(try version("2026-10-29T12:00:00Z").version == "26.10.5")
  }

  @Test func weekCrossingMonthsFollowsItsThursday() throws {
    // Sunday 1 November 2026 is in the week of Thursday 29 October.
    #expect(try version("2026-11-01T12:00:00Z").version == "26.10.5")
    // Wednesday 30 December 2026 is in the week of Thursday 31 December.
    #expect(try version("2026-12-30T12:00:00Z").version == "26.12.5")
    // Monday 28 December 2026's week has Thursday 31 December; Friday 1 January 2027's has it too.
    #expect(try version("2027-01-01T12:00:00Z").version == "26.12.5")
  }
  @Test func xtoolMetadataPreservesSignInAndPrivacyWithoutOverridingTheExecutable() throws {
    let workspace = HarmonyWorkspace.locate(environment: [:])
    let source = try Data(contentsOf: workspace.app.appending(path: "iOS/Info.plist"))
    let original = try #require(try PropertyListSerialization.propertyList(
      from: source, options: [], format: nil) as? [String: Any])
    let release = try version("2026-11-13T18:05:00Z")
    let generated = try release.infoPlist(appMetadata: source)
    let overrides = try #require(try PropertyListSerialization.propertyList(
      from: generated, options: [], format: nil) as? [String: Any])
    let bundled = ["CFBundleIdentifier": "im.alight.harmony", "CFBundleExecutable": "HarmonyiOS"]
      .mapValues { $0 as Any }.merging(overrides) { _, override in override }
    let identifier = try #require(bundled["CFBundleIdentifier"] as? String)
    let handlers = try #require(bundled["CFBundleURLTypes"] as? [[String: Any]])
    #expect(handlers.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains("alight." + identifier) == true })
    #expect(bundled["CFBundleExecutable"] as? String == "HarmonyiOS")
    #expect(bundled["CFBundleVersion"] as? String == release.build)
    #expect(bundled["CFBundleShortVersionString"] as? String == release.version)
    let descriptions = original.keys.filter { $0.hasPrefix("NS") && $0.hasSuffix("UsageDescription") }
    for key in descriptions {
      #expect(bundled[key] as? String == original[key] as? String)
    }
  }

}
