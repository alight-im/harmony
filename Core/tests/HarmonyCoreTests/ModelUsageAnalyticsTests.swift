import AI
import Foundation
import HarmonyCore
import ModelBoard
import Testing

/// Cache diagnosis and usage reports (docs/USAGE.md).
@Suite("Model usage analytics")
struct ModelUsageAnalyticsTests {
  private static let hour: Int64 = 3_600_000

  private static func fingerprint(
    tools: UInt64 = 1, system: UInt64 = 2, settings: UInt64 = 3, messages: [UInt64] = [10, 11], blocks: [Int]? = nil,
    toolHashes: [String: UInt64] = ["read": 1]
  ) -> PromptFingerprint {
    PromptFingerprint(
      tools: tools, toolHashes: toolHashes, system: system, systemCharacters: 100, settings: settings,
      messages: messages, blocks: blocks ?? messages.map { _ in 1 })
  }

  private static func previous(_ fingerprint: PromptFingerprint, at: Int64 = 0, login: String? = "a")
    -> PromptCacheObservation
  {
    PromptCacheObservation(fingerprint: fingerprint, at: at, login: login, cachedTokens: 100_000)
  }

  private static func verdict(
    _ current: PromptFingerprint, read: Int64, at: Int64 = 60_000, login: String? = "a",
    previous: PromptCacheObservation?
  ) -> PromptCacheVerdict {
    PromptCacheDiagnosis.verdict(
      current: current, at: at, login: login, cacheRead: read, lifetimeMs: hour, reportsCache: true,
      previous: previous)
  }

  @Test("a request that reads what the transcript cached is a hit, as is a small drop")
  func hits() {
    let earlier = Self.previous(Self.fingerprint())
    let next = Self.fingerprint(messages: [10, 11, 12])
    #expect(Self.verdict(next, read: 100_000, previous: earlier).outcome == .hit)
    // Under 95% but less than 2,000 tokens short is not a break.
    let small = PromptCacheObservation(fingerprint: Self.fingerprint(), at: 0, login: "a", cachedTokens: 30_000)
    #expect(Self.verdict(next, read: 28_100, previous: small).outcome == .hit)
  }

  @Test("new transcripts are cold, or hits when they read a shared prefix")
  func newTranscripts() {
    #expect(Self.verdict(Self.fingerprint(), read: 0, previous: nil).outcome == .cold)
    #expect(Self.verdict(Self.fingerprint(), read: 5_000, previous: nil).outcome == .hit)
    let off = PromptCacheDiagnosis.verdict(
      current: Self.fingerprint(), at: 0, login: nil, cacheRead: 0, lifetimeMs: nil, reportsCache: true, previous: nil)
    #expect(off.outcome == .uncached)
  }

  @Test("each changed part is named as the cause, in Claude Code's order")
  func causes() {
    let earlier = Self.previous(Self.fingerprint())
    let login = Self.verdict(Self.fingerprint(messages: [10, 11, 12]), read: 0, login: "b", previous: earlier)
    #expect(login.outcome == .miss)
    #expect(login.cause == .loginChanged)
    #expect(login.missedTokens == 100_000)

    let tools = Self.verdict(
      Self.fingerprint(tools: 9, messages: [10, 11, 12], toolHashes: ["read": 1, "write": 4]), read: 20_000,
      previous: earlier)
    #expect(tools.outcome == .partial)
    #expect(tools.cause == .toolsChanged)
    #expect(tools.detail == "tools changed (+1/-0 tools; added write)")

    #expect(Self.verdict(Self.fingerprint(system: 7), read: 0, previous: earlier).cause == .systemChanged)
    #expect(Self.verdict(Self.fingerprint(settings: 8), read: 0, previous: earlier).cause == .settingsChanged)

    let rewritten = Self.verdict(Self.fingerprint(messages: [10, 99, 12]), read: 0, previous: earlier)
    #expect(rewritten.cause == .historyRewritten)
    #expect(rewritten.detail == "messages rewritten from 1")

    let long = Self.fingerprint(messages: [10, 11, 12], blocks: [1, 1, 25])
    #expect(Self.verdict(long, read: 0, previous: earlier).cause == .lookbackExceeded)
  }

  @Test("an unchanged prompt broke by time: expired past the lifetime, else on the provider's side")
  func timing() {
    let earlier = Self.previous(Self.fingerprint())
    let next = Self.fingerprint(messages: [10, 11, 12])
    #expect(Self.verdict(next, read: 0, at: Self.hour + 1, previous: earlier).cause == .expired)
    #expect(Self.verdict(next, read: 0, at: 30_000, previous: earlier).cause == .serverSide)
  }

  @Test("fingerprints of equal requests match and a changed tool changes them")
  func fingerprints() throws {
    let model = try #require(ModelCatalog.all.first)
    let tool = AI.Tool(name: "read", description: "Reads.", inputSchema: Schema(.object([:])))
    let request = AI.Request(model: model, messages: [.user(text: "hi")], instructions: "Be brief.", tools: [tool])
    #expect(try PromptFingerprint(request) == PromptFingerprint(request))
    var changed = request
    changed.tools = [AI.Tool(name: "read", description: "Reads files.", inputSchema: Schema(.object([:])))]
    let before = try PromptFingerprint(request)
    let after = try PromptFingerprint(changed)
    #expect(before.tools != after.tools)
    #expect(before.system == after.system)
    #expect(before.messages == after.messages)
  }

  private static func record(
    _ call: String, at: Int64, purpose: ModelUsagePurpose = .work, cost: Int64, used: Double?, resets: Int64 = 1,
    cause: PromptCacheCause? = nil, missed: Int64 = 0
  ) -> ModelUsageRecord {
    ModelUsageRecord(
      owner: "o", call: call, at: at, purpose: purpose, provider: "anthropic", model: "claude-sonnet-5-5",
      login: "l", inputTokens: 10, cacheReadTokens: 100, cacheWriteTokens: 20, outputTokens: 5, costMicros: cost,
      cacheOutcome: cause == nil ? .hit : .miss, cacheCause: cause, missedTokens: missed,
      windows: used.map { [LoginUsageWindow(name: "5h", used: $0, resets: resets)] })
  }

  @Test("window points between two responses are shared by cost, and a reset counts from zero")
  func windowPoints() {
    let records = [
      Self.record("1", at: 1, cost: 300, used: 10),
      Self.record("2", at: 2, purpose: .memory, cost: 100, used: nil),
      Self.record("3", at: 3, cost: 0, used: 14),
      Self.record("4", at: 4, cost: 0, used: 2, resets: 2),
    ]
    let report = ModelUsageReport(records: records, grouping: .purpose)
    #expect(report.windows == [ModelUsageWindowSpend(login: "l", window: "5h", first: 10, last: 2, spent: 6, samples: 3)])
    let work = report.groups.first { $0.key == "work" }?.totals.windowPoints["5h"] ?? 0
    let memory = report.groups.first { $0.key == "memory" }?.totals.windowPoints["5h"] ?? 0
    // 4 points between calls 1 and 3 split 3:1 by cost; the reset's 2 all to call 3.
    #expect(abs(work - 5) < 0.0001)
    #expect(abs(memory - 1) < 0.0001)
    #expect(report.totals.calls == 4)
    #expect(report.groups.first?.key == "work")
  }

  @Test("cache breaks group by cause, most missed tokens first")
  func causesReport() {
    let records = [
      Self.record("1", at: 1, cost: 1, used: nil, cause: .toolsChanged, missed: 5_000),
      Self.record("2", at: 2, cost: 1, used: nil, cause: .expired, missed: 90_000),
      Self.record("3", at: 3, cost: 1, used: nil),
    ]
    let report = ModelUsageReport(records: records, grouping: .cause)
    #expect(report.causes.map(\.key) == ["expired", "toolsChanged"])
    #expect(report.totals.misses == 2)
    #expect(report.totals.missedTokens == 95_000)
    #expect(Set(report.groups.map(\.key)) == ["expired", "toolsChanged", "none"])
  }
}
