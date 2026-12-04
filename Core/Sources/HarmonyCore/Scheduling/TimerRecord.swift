import Foundation

/// One row of `timers`: something Harmony's scheduler fires later, once or on
/// a schedule (docs/SCHEDULER.md, Timers). A delayed plugin run is a `once`
/// timer. A Bot timer points at its private conversation.
public struct TimerRecord: Codable, Sendable, Equatable, Identifiable {
  /// What a timer runs when it fires.
  public enum Target: String, Codable, Sendable {
    /// An operation of an App's HSR plugin.
    case plugin
    /// Wakes the Agent Bot identified by the timer’s conversation id.
    case bot
  }

  public enum State: String, Codable, Sendable {
    case active
    /// A `once` timer after it fired.
    case finished
  }

  public var owner: String
  public var timer: String
  public var target: Target
  /// `plugin`: the App and its plugin's operation.
  public var app: String?
  public var operation: String?
  /// `plugin`: the App's own bytes, given back in the notification.
  public var payload: Data?
  public var schedule: TimerSchedule
  public var state: State
  /// When it fires next, in milliseconds since 1970; 0 when finished.
  public var nextRun: Int64
  /// The App or Agent Bot that created the timer.
  public var createdBy: String
  public var created: Int64
  public var updated: Int64

  public var id: String { timer }

  public init(
    owner: String, timer: String, target: Target, app: String? = nil, operation: String? = nil, payload: Data? = nil,
    schedule: TimerSchedule, state: State = .active, nextRun: Int64, createdBy: String, created: Int64, updated: Int64
  ) {
    self.owner = owner
    self.timer = timer
    self.target = target
    self.app = app
    self.operation = operation
    self.payload = payload
    self.schedule = schedule
    self.state = state
    self.nextRun = nextRun
    self.createdBy = createdBy
    self.created = created
    self.updated = updated
  }
}
