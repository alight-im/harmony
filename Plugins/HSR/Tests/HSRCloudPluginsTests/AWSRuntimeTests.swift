import Foundation
import Testing
@testable import HarmonyHSR

@Suite("AWS script runtime")
struct AWSRuntimeTests {
  @Test func readsAndWritesTheCLIsTimestamps() throws {
    let date = try #require(AWSTimestamp.date("2026-11-20T10:15:31+00:00"))
    #expect(date.timeIntervalSince1970 == 1_795_169_731)
    #expect(AWSTimestamp.date("2026-11-20T10:15:31Z") == date)
    #expect(AWSTimestamp.date("2026-11-20T11:15:31.500000+01:00")?.timeIntervalSince1970 == 1_795_169_731.5)
    #expect(AWSTimestamp.text(date) == "2026-11-20T10:15:31Z")
    #expect(AWSTimestamp.date("not a date") == nil)
  }

  private struct Tagged: Codable, Sendable {
    @AWSTagList<AWSKeyValueSpelling.Pascal> var tags: [String: String]?
    @AWSFilterList var filters: [String: [String]]?
    var name: String?

    enum CodingKeys: String, CodingKey { case tags = "Tags", filters = "Filters", name = "Name" }
  }

  @Test func tagsAndFiltersAreDictionariesOnBothSides() throws {
    let decoded = try AWSCoding.decode(
      Tagged.self, from: #"{"Tags":[{"Key":"team","Value":"web"},{"Key":"empty"}],"Name":"x"}"#, service: "ec2", operation: "t")
    #expect(decoded.tags == ["team": "web", "empty": ""])
    #expect(decoded.filters == nil)
    let encoded = try AWSCoding.json(
      Tagged(tags: nil, filters: ["instance-state-name": ["running"]], name: nil), service: "ec2", operation: "t")
    #expect(encoded == #"{"Filters":[{"Name":"instance-state-name","Values":["running"]}]}"#)
  }

  @Test func sumsGroupedCostsFromCostExplorersAnswer() throws {
    let text = try CloudPluginFixtures.text("aws-ce-get-cost-and-usage.json")
    let response = try AWSCoding.decode(AWSCostResponse.self, from: text, service: "ce", operation: "get-cost-and-usage")
    let period = try #require(response.resultsByTime?.first?.period)
    #expect(abs(period.total - 42.7034567) < 0.000001)
    #expect(period.groups.count == 2)
    #expect(period.estimated)
    let request = try AWSCoding.json(
      AWSCostRequest(start: Date(timeIntervalSince1970: 1_761_955_200), end: Date(timeIntervalSince1970: 1_764_288_000),
        granularity: .monthly, byService: true), service: "ce", operation: "get-cost-and-usage")
    #expect(request.contains(#""TimePeriod":{"End":"2025-11-28","Start":"2025-11-01"}"#))
  }

  @Test func anEmptyAnswerReadsAsAnEmptyObjectAndABadOneIsATypedError() throws {
    _ = try AWSCoding.decode(AWSNoOutput.self, from: "\n", service: "ec2", operation: "reboot-instances")
    #expect(throws: AWSError.self) {
      try AWSCoding.decode([String].self, from: "{}", service: "ec2", operation: "x")
    }
  }
}
