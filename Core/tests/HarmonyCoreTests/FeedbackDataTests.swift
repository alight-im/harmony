import HarmonyCore
import KwiftDB
import Testing

@Suite("Feedback data")
struct FeedbackDataTests {
  @Test("multiple screenshots survive sending and querying alongside legacy reports", .timeLimit(.minutes(1)))
  func screenshots() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let (query, _) = try await harness.subscribe(
      replica, .feedbackReports, try ValueEncoder().encode(FeedbackReportsQuery()))
    let old = FeedbackReportSave(
      report: "old", kind: .bug, text: "", screenshot: "files/ada/one", device: "phone",
      system: "iOS", app: "1", screen: "chat", conversation: nil, severity: nil, at: 1)
    let current = FeedbackReportSave(
      report: "new", kind: .bug, text: "", screenshot: "files/ada/two", device: "phone",
      system: "iOS", app: "1", screen: "chat", conversation: nil, severity: nil, at: 2,
      additionalScreenshots: ["files/ada/three", "files/ada/four"])
    let first = try await replica.mutate(
      name: HarmonyMutationName.feedbackSend.rawValue, arguments: try ValueEncoder().encode(old))
    let second = try await replica.mutate(
      name: HarmonyMutationName.feedbackSend.rawValue, arguments: try ValueEncoder().encode(current))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(first, in: events) == .value(.text("old")))
    #expect(SyncHarness.outcome(second, in: events) == .value(.text("new")))
    let listed = try ValueDecoder().decode(
      [FeedbackReportListing].self, from: try #require(SyncHarness.latest(query, in: events)))
    #expect(listed.map(\.report.allScreenshots) == [
      ["files/ada/two", "files/ada/three", "files/ada/four"], ["files/ada/one"],
    ])
    #expect(listed.first?.report.screenshot == "files/ada/two")
    await harness.close()
  }
}
