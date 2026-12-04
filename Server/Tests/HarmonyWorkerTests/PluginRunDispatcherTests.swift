import Foundation
import Synchronization
import HarmonyCore
import Kten
import KwiftDB
import Testing

@testable import HarmonyWorker

/// The scheduler fires timers and delivers runs to the newest online
/// computer, retrying failed attempts (docs/SCHEDULER.md;
/// PLUGIN_ARCHITECTURE.md, Delivery).
@Suite("Plugin run dispatcher")
struct PluginRunDispatcherTests {
  static let owner = "ada"
  static let start: Int64 = 1_790_000_000_000

  /// A clock the test moves.
  final class Clock: Sendable {
    let now: Mutex<Int64>
    init(_ value: Int64) { now = Mutex(value) }
    func read() -> Int64 { now.withLock { $0 } }
    func move(to value: Int64) { now.withLock { $0 = value } }
  }

  static func seed(_ harness: SyncHarness, enabled: Bool = true) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(AppRecord(owner: owner, app: "indexer", name: "Indexer", enabled: enabled, current: "1", updated: start))
      try await rows.save(TunnelDeviceRecord(
        owner: owner, device: "old-mac", name: "Old", platform: .macOS, keyHash: "k", seen: start - 30_000, created: 0))
      try await rows.save(TunnelDeviceRecord(
        owner: owner, device: "mac", name: "Mac", platform: .macOS, keyHash: "k", seen: start - 1_000, created: 0))
      try await rows.save(TimerRecord(
        owner: owner, timer: "t1", target: .plugin, app: "indexer", operation: "reindex", payload: Data([7]),
        schedule: .once(at: start), nextRun: start, createdBy: "indexer", created: start - 300_000, updated: start - 300_000))
    }
  }

  /// Finishes `call` with the HSR answer `answer`, as a computer does.
  static func finish(_ harness: SyncHarness, call: String, answer: SentAnswer) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      guard var record = try await rows.find(TunnelCallRecord.Key(owner: owner, call: call)) else {
        throw FunctionFailure.refused("no call \(call)")
      }
      record.state = .done
      record.output = try KtenEncoder().encode(answer).base64EncodedString()
      try await rows.save(record)
    }
  }

  @Test("a delayed run fires, fails once, is retried and ends done", .timeLimit(.minutes(1)))
  func retriedUntilDone() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let clock = Clock(Self.start)
    let dispatcher = PluginRunDispatcher(server: harness.server, database: harness.database, now: { clock.read() })

    try await dispatcher.pass()
    let run = "t1-\(Self.start)"
    var record = try #require(try await harness.find(ScheduledRunRecord.Key(owner: Self.owner, run: run)))
    #expect(try await harness.find(TimerRecord.Key(owner: Self.owner, timer: "t1"))?.state == .finished)
    #expect(record.state == .sent && record.attempts == 1 && record.device == "mac")
    let call = try #require(try await harness.find(TunnelCallRecord.Key(owner: Self.owner, call: "run-\(run)-1")))
    #expect(call.device == "mac" && call.input.tool == TunnelTool.hostCall.rawValue)
    let request = try KtenDecoder().decode(SentRequest.self, from: try #require(call.input.request))
    #expect(request.plugin == "indexer" && request.operation == "reindex" && request.appID == "indexer")
    let notice = try KtenDecoder().decode(PluginRunNotice.self, from: request.payload)
    #expect(notice.run == run && notice.attempt == 1 && notice.payload == Data([7]) && notice.kind == "plugin")

    try await Self.finish(harness, call: "run-\(run)-1", answer: SentAnswer(error: "index locked"))
    try await dispatcher.pass()
    record = try #require(try await harness.find(ScheduledRunRecord.Key(owner: Self.owner, run: run)))
    #expect(record.state == .queued && record.error == "index locked" && record.due == Self.start + 30_000)

    clock.move(to: Self.start + 30_000)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      var device = try #require(try await rows.find(TunnelDeviceRecord.Key(owner: Self.owner, device: "mac")))
      device.seen = Self.start + 29_000
      try await rows.save(device)
    }
    try await dispatcher.pass()
    try await Self.finish(harness, call: "run-\(run)-2", answer: SentAnswer(payload: try KtenEncoder().encode(true)))
    try await dispatcher.pass()
    record = try #require(try await harness.find(ScheduledRunRecord.Key(owner: Self.owner, run: run)))
    #expect(record.state == .done && record.attempts == 2 && record.ended == Self.start + 30_000)
    await harness.close()
  }

  @Test("a run of a disabled App fails without retries", .timeLimit(.minutes(1)))
  func disabledApp() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness, enabled: false)
    let dispatcher = PluginRunDispatcher(server: harness.server, database: harness.database, now: { Self.start })
    try await dispatcher.pass()
    let record = try #require(try await harness.find(ScheduledRunRecord.Key(owner: Self.owner, run: "t1-\(Self.start)")))
    #expect(record.state == .failed && record.error == "Indexer is not enabled." && record.attempts == 0)
    await harness.close()
  }

  @Test("with no computer online a due run waits without using an attempt", .timeLimit(.minutes(1)))
  func waitsForAComputer() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let dispatcher = PluginRunDispatcher(server: harness.server, database: harness.database, now: { Self.start + 600_000 })
    try await dispatcher.pass()
    let record = try #require(try await harness.find(ScheduledRunRecord.Key(owner: Self.owner, run: "t1-\(Self.start)")))
    #expect(record.state == .queued && record.attempts == 0)
    await harness.close()
  }

  /// The HSR host request as the computer reads it.
  struct SentRequest: Decodable {
    var plugin: String
    var component: String
    var operation: String
    var payload: Data
    var appID: String
  }

  /// The HSR answer as a computer sends it back.
  struct SentAnswer: Encodable {
    var payload: Data?
    var error: String?
  }
}
