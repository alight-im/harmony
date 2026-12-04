import Foundation
import KwiftDB

/// `harmony-plugin-run-schedule` and `harmony-plugin-run-cancel`: delayed
/// plugin runs, `once` timers on Harmony's scheduler (docs/SCHEDULER.md).
enum PluginRunMutations {
  /// The longest delay, in milliseconds: 30 days.
  static let longestDelay: Int64 = 30 * 24 * 60 * 60 * 1_000
  /// The largest payload, in bytes.
  static let largestPayload = 64 * 1024
  /// The most active timers one App has.
  static let maximumTimers = 1_000

  static let schedule = MutationFunction(name: HarmonyMutationName.pluginRunSchedule.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let request = try Check.arguments(PluginRunSchedule.self, from: arguments)
    try Check.id(request.timer, "timer")
    guard BotRecord.id(forConversation: request.timer) == nil else { throw FunctionFailure.refused("reserved timer id") }
    try Check.id(request.app, "App")
    guard !request.operation.isEmpty, request.operation.count <= 128 else { throw FunctionFailure.refused("invalid operation") }
    guard (0...longestDelay).contains(request.delay) else {
      throw FunctionFailure.refused("a delayed run is 0 seconds to 30 days away")
    }
    guard (request.payload?.count ?? 0) <= largestPayload else {
      throw FunctionFailure.refused("a delayed run's payload is at most 64 KiB")
    }
    let rows = HarmonyRows(run)
    let active = try await rows.all(TimerRecord.self, where: [
      .equals("owner", owner), .equals("target", TimerRecord.Target.plugin), .equals("createdBy", request.app), .equals("state", TimerRecord.State.active),
    ])
    guard active.count < maximumTimers else {
      throw FunctionFailure.refused("an App has at most \(maximumTimers) delayed runs waiting")
    }
    let due = request.at + request.delay
    let record = TimerRecord(
      owner: owner, timer: request.timer, target: .plugin, app: request.app, operation: request.operation,
      payload: request.payload, schedule: .once(at: due), nextRun: due, createdBy: request.app,
      created: request.at, updated: request.at)
    try await rows.save(record)
    return .text(record.timer)
  }

  static let cancel = MutationFunction(name: HarmonyMutationName.pluginRunCancel.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(PluginRunCancel.self, from: arguments)
    let rows = HarmonyRows(run)
    let key = TimerRecord.Key(owner: owner, timer: target.timer)
    guard let timer = try await rows.find(key), timer.target == .plugin, timer.createdBy == target.app, timer.state == .active else {
      return .bool(false)
    }
    try await rows.remove(key)
    return .bool(true)
  }
}
