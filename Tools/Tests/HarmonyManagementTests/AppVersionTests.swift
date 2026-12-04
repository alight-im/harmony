import Foundation
import Testing

@testable import HarmonyManagement

@Suite struct AppVersionTests {
  private func version(_ iso: String) throws -> AppVersion {
    let date = try #require(ISO8601DateFormatter().date(from: iso))
    return AppVersion(date: date, timeZone: try #require(TimeZone(identifier: "UTC")))
  }

  @Test func versionIsTheBuildsDateWithoutLeadingZeros() throws {
    let morning = try version("2027-01-05T08:09:00Z")
    #expect(morning.version == "2027.1.5")
    #expect(morning.build == "202701050809")
  }

  @Test func eachDayIsItsOwnRelease() throws {
    #expect(try version("2026-12-31T23:59:00Z").version == "2026.12.31")
    #expect(try version("2027-01-01T00:00:00Z").version == "2027.1.1")
  }
}
