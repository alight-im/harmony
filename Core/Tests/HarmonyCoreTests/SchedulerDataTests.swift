import AlightPaperKit
import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Hooks, the runs page changes add, and delayed plugin runs
/// (docs/PLUGIN_ARCHITECTURE.md, Hooks and delayed runs; docs/SCHEDULER.md).
@Suite("Scheduler data")
struct SchedulerDataTests {
  static let at: Int64 = 1_790_000_000_000

  static func mutate(_ replica: Replica, _ name: HarmonyMutationName, _ arguments: some Encodable) async throws -> Number {
    try await replica.mutate(name: name.rawValue, arguments: try ValueEncoder().encode(arguments))
  }

  static func runs(_ harness: SyncHarness) async throws -> [ScheduledRunRecord] {
    try await harness.server.change { run in try await HarmonyRows(run).all(ScheduledRunRecord.self) }
  }

  @Test("a page change notifies other Apps' hooks once per page, without data", .timeLimit(.minutes(1)))
  func pageHooks() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    _ = try await Self.mutate(replica, .pluginHookSave, PluginHookSave(
      app: "indexer", hook: "pages", event: .pageUpdated, operation: "pages.changed", at: Self.at))
    _ = try await Self.mutate(replica, .pluginHookSave, PluginHookSave(
      app: "notes", hook: "mine", event: .pageUpdated, operation: "pages.changed", at: Self.at))
    _ = try await Self.mutate(replica, .pluginHookSave, PluginHookSave(
      app: "other", hook: "one", event: .pageUpdated, operation: "p", page: "elsewhere", at: Self.at))
    _ = try await Self.mutate(replica, .pageSave, PageSave(page: "p", title: "One", app: "notes", at: Self.at + 1))
    _ = try await Self.mutate(replica, .pageSave, PageSave(page: "p", title: "Two", at: Self.at + 2))
    try await harness.sync(replica)

    let runs = try await Self.runs(harness)
    // Notes made the first change, so only the indexer hears of it; the
    // second change folds into the indexer's run that has not been sent.
    #expect(runs.count == 2)
    let indexer = try #require(runs.first { $0.app == "indexer" })
    #expect(indexer.kind == .hook && indexer.page == "p" && indexer.version == 2 && indexer.change == "updated")
    #expect(indexer.payload == nil && indexer.state == .queued && indexer.due == Self.at + 1)
    let notes = try #require(runs.first { $0.app == "notes" })
    #expect(notes.version == 2)

    _ = try await Self.mutate(replica, .pageDelete, PageTarget(page: "p", at: Self.at + 3))
    try await harness.sync(replica)
    let afterDelete = try await Self.runs(harness)
    #expect(afterDelete.count == 2)
    #expect(afterDelete.allSatisfy { $0.change == "deleted" })
    await harness.close()
  }

  @Test("a delayed run is a once timer, capped and cancellable", .timeLimit(.minutes(1)))
  func delayedRuns() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let scheduled = try await Self.mutate(replica, .pluginRunSchedule, PluginRunSchedule(
      timer: "t1", app: "indexer", operation: "reindex", delay: 300_000, payload: Data([1, 2]), at: Self.at))
    let tooLate = try await Self.mutate(replica, .pluginRunSchedule, PluginRunSchedule(
      timer: "t2", app: "indexer", operation: "reindex", delay: 31 * 86_400_000, at: Self.at))
    let tooBig = try await Self.mutate(replica, .pluginRunSchedule, PluginRunSchedule(
      timer: "t3", app: "indexer", operation: "reindex", delay: 0, payload: Data(count: 65 * 1024), at: Self.at))
    var events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(scheduled, in: events) == .value(.text("t1")))
    #expect(SyncHarness.outcome(tooLate, in: events) == .failure("a delayed run is 0 seconds to 30 days away"))
    #expect(SyncHarness.outcome(tooBig, in: events) == .failure("a delayed run's payload is at most 64 KiB"))
    let timer = try await harness.server.change { run in
      try await HarmonyRows(run).find(TimerRecord.Key(owner: "ada", timer: "t1"))
    }
    #expect(timer?.nextRun == Self.at + 300_000 && timer?.schedule.kind == .once && timer?.createdBy == "indexer")

    let wrongApp = try await Self.mutate(replica, .pluginRunCancel, PluginRunCancel(app: "notes", timer: "t1"))
    let cancelled = try await Self.mutate(replica, .pluginRunCancel, PluginRunCancel(app: "indexer", timer: "t1"))
    events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(wrongApp, in: events) == .value(.bool(false)))
    #expect(SyncHarness.outcome(cancelled, in: events) == .value(.bool(true)))
    await harness.close()
  }
}
