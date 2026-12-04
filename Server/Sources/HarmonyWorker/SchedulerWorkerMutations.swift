import Foundation
import HarmonyCore
import KwiftDB

/// The worker's mutations for Harmony's scheduler (docs/SCHEDULER.md). Each
/// re-checks the rows on the leader and is safe to run twice.
enum SchedulerWorkerMutations {
  /// Fires a due timer: adds its run unless its last run has not ended,
  /// then moves `nextRun` on, or finishes a `once` timer.
  static func fire(_ rows: HarmonyRows, _ fire: TimerFire) async throws -> TimerFireOutcome {
    guard var timer = try await rows.find(TimerRecord.Key(owner: fire.owner, timer: fire.timer)),
      timer.state == .active, timer.nextRun <= fire.at
    else { return .notDue }
    if timer.target == .bot {
      guard let bot = BotRecord.id(forConversation: timer.timer) else { throw FunctionFailure.refused("invalid Bot timer") }
      // The Chat Bot's hourly wake is an event in its one thread, not a task.
      if bot == BotRecord.chatID {
        let due = timer.nextRun
        try await advance(&timer, at: fire.at, rows: rows)
        return try await BotMutations.checkIn(owner: fire.owner, due: due, at: fire.at, rows: rows) ? .fired : .skipped
      }
      let wake = BotWakeRecord(owner: fire.owner, bot: bot, timer: timer.timer, due: timer.nextRun, created: fire.at)
      let queued = try await BotWakeQueue.enqueue(rows, owner: fire.owner, bot: bot,
        timer: timer.timer, due: timer.nextRun, at: fire.at)
      try await advance(&timer, at: fire.at, rows: rows)
      if queued != .unavailable, try await BotMutations.consume(wake, at: fire.at, rows: rows) { return .fired }
      if let thread = try await rows.find(ConversationRecord.Key(owner: fire.owner, conversation: timer.timer)) {
        try await rows.updateTimeline(for: thread, bot: bot, previous: thread, timer: timer)
      }
      return .skipped
    }
    let open = try await rows.all(ScheduledRunRecord.self, where: [
      .equals("owner", fire.owner), .equals("timer", fire.timer),
    ]).filter { $0.state == .queued || $0.state == .sent }
    let outcome: TimerFireOutcome
    if open.isEmpty, let app = timer.app, let operation = timer.operation {
      try await rows.save(ScheduledRunRecord(
        owner: fire.owner, run: "\(timer.timer)-\(timer.nextRun)", timer: timer.timer, kind: .plugin, app: app,
        operation: operation, payload: timer.payload, due: timer.nextRun, created: fire.at, updated: fire.at))
      outcome = .fired
    } else {
      outcome = .skipped
    }
    try await advance(&timer, at: fire.at, rows: rows)
    return outcome
  }

  private static func advance(_ timer: inout TimerRecord, at: Int64, rows: HarmonyRows) async throws {
    if let next = timer.schedule.next(after: at), timer.schedule.kind != .once {
      timer.nextRun = next
    } else {
      timer.state = .finished
      timer.nextRun = 0
    }
    timer.updated = at
    try await rows.save(timer)
  }

  /// Sends a due queued run to `send.device` as a forwarded call.
  static func send(_ rows: HarmonyRows, _ send: PluginRunSend) async throws -> PluginRunSendOutcome {
    guard var run = try await rows.find(ScheduledRunRecord.Key(owner: send.owner, run: send.run)),
      run.state == .queued, run.due <= send.at
    else { return .notSent }
    let installed = try await rows.find(AppRecord.Key(owner: send.owner, app: run.app))
    guard installed?.enabled == true else {
      run.state = .failed
      run.error = "\(installed?.name ?? run.app) is not enabled."
      run.ended = send.at
      run.updated = send.at
      try await rows.save(run)
      return .appNotEnabled
    }
    if run.kind == .hook, let hook = run.hook {
      let out = try await rows.all(ScheduledRunRecord.self, where: [
        .equals("owner", send.owner), .equals("state", ScheduledRunRecord.State.sent),
        .equals("app", run.app), .equals("hook", hook),
      ])
      guard !out.contains(where: { $0.page == run.page }) else { return .notSent }
    }
    guard let device = try await rows.find(TunnelDeviceRecord.Key(owner: send.owner, device: send.device)),
      device.isOnline(at: send.at)
    else { return .notSent }
    let timeout = ScheduledRunRecord.attemptTimeout / 1_000 - 60
    let call = TunnelCallRecord(
      owner: send.owner, call: send.call, device: device.device, conversation: "",
      input: TunnelCallInput(tool: .hostCall, timeout: timeout, request: send.request), folder: "",
      created: send.at, updated: send.at)
    if try await rows.find(call.key) == nil { try await rows.save(call) }
    run.state = .sent
    run.attempts += 1
    run.device = device.device
    run.call = send.call
    run.updated = send.at
    try await rows.save(run)
    return .sent
  }

  /// Ends the attempt out with `settle.call`.
  static func settle(_ rows: HarmonyRows, _ settle: PluginRunSettle) async throws -> PluginRunSettleOutcome {
    guard var run = try await rows.find(ScheduledRunRecord.Key(owner: settle.owner, run: settle.run)),
      run.state == .sent, run.call == settle.call
    else { return .unchanged }
    run.updated = settle.at
    let outcome: PluginRunSettleOutcome
    if let error = settle.error {
      run.error = error
      if run.attempts >= ScheduledRunRecord.maximumAttempts {
        run.state = .failed
        run.ended = settle.at
        outcome = .failed
      } else {
        let delays = ScheduledRunRecord.retryDelays
        run.state = .queued
        run.due = settle.at + delays[min(Int(run.attempts) - 1, delays.count - 1)]
        outcome = .retry
      }
    } else {
      run.state = .done
      run.error = nil
      run.ended = settle.at
      outcome = .done
    }
    run.call = nil
    try await rows.save(run)
    return outcome
  }

  /// Deletes `done` runs a day after they ended, `failed` ones after 7
  /// days, and finished timers a day after they finished.
  static func prune(_ rows: HarmonyRows, _ prune: ScheduledRunsPrune) async throws {
    for run in try await rows.all(ScheduledRunRecord.self, where: []) {
      guard let ended = run.ended else { continue }
      let keep: Int64 = run.state == .failed ? 7 * 86_400_000 : 86_400_000
      if ended < prune.now - keep { try await rows.remove(run.key) }
    }
    for timer in try await rows.all(TimerRecord.self, where: [.equals("state", TimerRecord.State.finished)])
    where timer.updated < prune.now - 86_400_000 {
      try await rows.remove(timer.key)
    }
  }
}
