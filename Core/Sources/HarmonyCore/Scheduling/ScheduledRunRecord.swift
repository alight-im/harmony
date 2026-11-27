import Foundation

/// One row of `scheduled_runs`: one thing Harmony's scheduler delivers, a
/// timer's plugin run or a hook run (docs/SCHEDULER.md, Runs).
public struct ScheduledRunRecord: Codable, Sendable, Equatable, Identifiable {
  public enum Kind: String, Codable, Sendable {
    /// A timer's run of an App's plugin, such as a delayed run.
    case plugin
    /// A hook's notification.
    case hook
  }

  public enum State: String, Codable, Sendable, CaseIterable {
    /// Waiting to be sent: its time, or a computer.
    case queued
    /// Its call is out on a computer.
    case sent
    case done
    case failed
  }

  /// How many times a run is sent at most.
  public static let maximumAttempts: Int64 = 5
  /// How long after each failed attempt the run is sent again, in milliseconds.
  public static let retryDelays: [Int64] = [30_000, 120_000, 480_000, 1_920_000]
  /// How long an attempt may take before it counts as failed, in milliseconds.
  public static let attemptTimeout: Int64 = 180_000

  public var owner: String
  public var run: String
  /// The timer; nil for a hook run.
  public var timer: String?
  public var kind: Kind
  /// The App and the operation of its HSR plugin.
  public var app: String
  public var operation: String
  /// A timer's payload.
  public var payload: Data?
  /// A hook run's hook and notification fields.
  public var hook: String?
  public var event: String?
  public var page: String?
  public var version: Int64?
  public var change: String?
  public var due: Int64
  public var state: State
  public var attempts: Int64
  /// The computer and tunnel call of the attempt out.
  public var device: String?
  public var call: String?
  /// The last attempt's failure.
  public var error: String?
  public var ended: Int64?
  public var created: Int64
  public var updated: Int64

  public var id: String { run }

  public init(
    owner: String, run: String, timer: String? = nil, kind: Kind, app: String, operation: String, payload: Data? = nil,
    hook: String? = nil, event: String? = nil, page: String? = nil, version: Int64? = nil, change: String? = nil,
    due: Int64, state: State = .queued, attempts: Int64 = 0, device: String? = nil, call: String? = nil,
    error: String? = nil, ended: Int64? = nil, created: Int64, updated: Int64
  ) {
    self.owner = owner
    self.run = run
    self.timer = timer
    self.kind = kind
    self.app = app
    self.operation = operation
    self.payload = payload
    self.hook = hook
    self.event = event
    self.page = page
    self.version = version
    self.change = change
    self.due = due
    self.state = state
    self.attempts = attempts
    self.device = device
    self.call = call
    self.error = error
    self.ended = ended
    self.created = created
    self.updated = updated
  }
}
