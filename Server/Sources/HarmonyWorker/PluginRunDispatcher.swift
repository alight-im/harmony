import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// Delivers Harmony's scheduled runs (docs/SCHEDULER.md;
/// PLUGIN_ARCHITECTURE.md, Delivery): fires due timers, sends due runs to the
/// account's online computer seen most recently, and settles the attempts
/// that ended.
///
/// Every instance runs one. Reads come from this instance's copy and only
/// suggest what to do; every write is a worker mutation that re-checks on
/// the leader, so two instances never send one attempt twice.
public struct PluginRunDispatcher: Sendable {
  /// How often it looks.
  public static let interval: Duration = .seconds(5)

  private static let logger = Logger(label: "harmony.scheduler")

  private let server: SyncServer
  private let database: Database
  private let now: @Sendable () -> Int64

  public init(server: SyncServer, database: Database, now: @escaping @Sendable () -> Int64) {
    self.server = server
    self.database = database
    self.now = now
  }

  /// Looks every ``interval`` until cancelled; prunes once an hour.
  public func run() async {
    var pruned: Int64 = 0
    while !Task.isCancelled {
      do { try await pass() } catch {
        Self.logger.error("scheduler pass failed", metadata: ["error": "\(error)"])
      }
      let time = now()
      if time - pruned > 3_600_000 {
        pruned = time
        do { try await server.call(.scheduledRunsPrune, ScheduledRunsPrune(now: time)) } catch {
          Self.logger.error("scheduled runs prune failed", metadata: ["error": "\(error)"])
        }
      }
      do { try await Task.sleep(for: Self.interval) } catch { return }
    }
  }

  /// One look: timers, then attempts out, then runs due.
  func pass() async throws {
    let time = now()
    let timers = try await WorkerReads.read(database) { rows in
      try await rows.all(TimerRecord.self, where: [.equals("state", TimerRecord.State.active)])
    }
    for timer in timers where timer.nextRun <= time {
      let outcome = try await server.call(
        .timerFire, TimerFire(owner: timer.owner, timer: timer.timer, at: time), answer: TimerFireOutcome.self)
      if outcome == .skipped {
        Self.logger.notice("timer time skipped: its last run has not ended", metadata: [
          "owner": "\(timer.owner)", "timer": "\(timer.timer)", "app": "\(timer.app ?? "")",
        ])
      }
    }
    // Read after firing, so a run a timer just added goes out in this pass.
    let (runs, devices) = try await WorkerReads.read(database) { rows in
      (
        try await rows.all(ScheduledRunRecord.self, where: [.equals("state", ScheduledRunRecord.State.queued)])
          + rows.all(ScheduledRunRecord.self, where: [.equals("state", ScheduledRunRecord.State.sent)]),
        try await rows.all(TunnelDeviceRecord.self, where: [])
      )
    }
    for run in runs where run.state == .sent {
      try await follow(run, at: time)
    }
    for run in runs where run.state == .queued && run.due <= time {
      let online = devices.filter { $0.owner == run.owner && $0.isOnline(at: time) }
      guard let device = online.max(by: { ($0.seen ?? 0) < ($1.seen ?? 0) }) else { continue }
      let attempt = run.attempts + 1
      let outcome = try await server.call(.pluginRunSend, PluginRunSend(
        owner: run.owner, run: run.run, device: device.device, call: "run-\(run.run)-\(attempt)",
        request: try JSONEncoder().encode(try PluginHostRequest(run, attempt: attempt)), at: time),
        answer: PluginRunSendOutcome.self)
      if outcome == .appNotEnabled {
        Self.logger.notice("plugin run failed: its App is not enabled", metadata: metadata(run))
      }
    }
  }

  /// Settles a sent attempt whose call ended or ran out of time.
  private func follow(_ run: ScheduledRunRecord, at time: Int64) async throws {
    guard let callID = run.call else { return }
    let call = try await WorkerReads.read(database) { rows in
      try await rows.find(TunnelCallRecord.Key(owner: run.owner, call: callID))
    }
    let error: String?
    switch call?.state {
    case .done?:
      error = PluginHostRequest.error(inOutput: call?.output)
    case .cancelled?:
      error = "The call was cancelled on the computer."
    case nil:
      error = "The call is gone."
    case .queued?, .running?:
      guard run.updated + ScheduledRunRecord.attemptTimeout < time else { return }
      try await server.call(.tunnelCallCancel, TunnelCallCancel(owner: run.owner, call: callID, at: time))
      error = "The computer did not answer within \(ScheduledRunRecord.attemptTimeout / 1_000) seconds."
    }
    let outcome = try await server.call(.pluginRunSettle, PluginRunSettle(
      owner: run.owner, run: run.run, call: callID, error: error, at: time), answer: PluginRunSettleOutcome.self)
    switch outcome {
    case .failed:
      Self.logger.error("plugin run failed after \(run.attempts) attempts", metadata: metadata(run).merging(
        ["error": "\(error ?? "")"], uniquingKeysWith: { $1 }))
    case .retry:
      Self.logger.warning("plugin run attempt failed; it goes again", metadata: metadata(run).merging(
        ["error": "\(error ?? "")"], uniquingKeysWith: { $1 }))
    case .done, .unchanged:
      break
    }
  }

  private func metadata(_ run: ScheduledRunRecord) -> Logger.Metadata {
    ["owner": "\(run.owner)", "run": "\(run.run)", "app": "\(run.app)", "operation": "\(run.operation)"]
  }
}
