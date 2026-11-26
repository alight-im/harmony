import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

/// A debug build's log lines reach the server, which logs and deletes them
/// (docs/DATA.md, Device logs).
@Suite("Device logs")
struct DeviceLogTests {
  @Test("lines an app sends are kept until the printer has logged them")
  func sentThenPrinted() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica(Chat.owner)
    let lines = [
      DeviceLogEntry(entry: "0000000000001-000000000", level: "debug", label: "harmony.conversation", message: "messages", metadata: "rows=3", at: 1),
      DeviceLogEntry(entry: "0000000000001-000000001", level: "error", label: "harmony.app", message: "failed", at: 2),
    ]
    let outcome = try await send(DeviceLogBatch(device: "ios", entries: lines), from: replica, on: harness)
    #expect(outcome == .value(.number(Number(Int64(2)))))
    let key = DeviceLogRecord.Key(owner: Chat.owner, device: "ios", entry: lines[1].entry)
    #expect(try await harness.find(key)?.message == "failed")

    try await DeviceLogPrinter(server: harness.server, database: harness.database).printWaiting()
    #expect(try await harness.find(key) == nil)
    #expect(try await harness.find(DeviceLogRecord.Key(owner: Chat.owner, device: "ios", entry: lines[0].entry)) == nil)
    await harness.close()
  }

  @Test("a batch over the limit is refused")
  func oversizedBatchRefused() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica(Chat.owner)
    let lines = (0...DeviceLogBatch.maximumEntries).map { number in
      DeviceLogEntry(entry: "line-\(number)", level: "info", label: "test", message: "x", at: Int64(number))
    }
    let outcome = try await send(DeviceLogBatch(device: "ios", entries: lines), from: replica, on: harness)
    guard case .failure(let reason)? = outcome else { Issue.record("not refused: \(String(describing: outcome))"); return }
    #expect(reason.contains("too many log lines"))
    await harness.close()
  }

  /// Sends `batch` the way the app does and returns the server's outcome.
  private func send(_ batch: DeviceLogBatch, from replica: Replica, on harness: SyncHarness) async throws -> SyncMutationOutcome? {
    let number = try await replica.mutate(name: HarmonyMutationName.deviceLog.rawValue, arguments: try ValueEncoder().encode(batch))
    for case .done(let done, let outcome) in try await harness.sync(replica) where done == number { return outcome }
    return nil
  }
}
