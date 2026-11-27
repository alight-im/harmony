import Foundation

/// Arguments of `harmony-timer-fire`: fire `timer` of `owner` if it is due
/// at `at` (docs/SCHEDULER.md, Timers).
struct TimerFire: Codable, Sendable {
  var owner: String
  var timer: String
  var at: Int64
}

/// What `harmony-timer-fire` did.
enum TimerFireOutcome: String, Codable, Sendable {
  /// It added a run.
  case fired
  /// Its last run had not ended, so this time added none.
  case skipped
  /// It was not due, or is gone.
  case notDue
}

/// Arguments of `harmony-plugin-run-send`: send `run` as tunnel call `call`
/// to `device`, with the HSR host request `request` (docs/PLUGIN_ARCHITECTURE.md,
/// Delivery).
struct PluginRunSend: Codable, Sendable {
  var owner: String
  var run: String
  var device: String
  var call: String
  var request: Data
  var at: Int64
}

/// What `harmony-plugin-run-send` did.
enum PluginRunSendOutcome: String, Codable, Sendable {
  case sent
  /// The run's App is not enabled: the run failed without retries.
  case appNotEnabled
  /// Not queued, not due, the computer is offline, or an earlier run of its
  /// hook and page is out.
  case notSent
}

/// Arguments of `harmony-plugin-run-settle`: the attempt `call` of `run`
/// ended, with `error` when it failed.
struct PluginRunSettle: Codable, Sendable {
  var owner: String
  var run: String
  var call: String
  var error: String?
  var at: Int64
}

/// What `harmony-plugin-run-settle` did.
enum PluginRunSettleOutcome: String, Codable, Sendable {
  case done
  /// It goes again at its retry time.
  case retry
  case failed
  /// The run is not out with that call any more.
  case unchanged
}

/// Arguments of `harmony-scheduled-runs-prune`: the time it is now.
struct ScheduledRunsPrune: Codable, Sendable {
  var now: Int64
}
