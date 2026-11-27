import Foundation

/// What a plugin run hands the App's plugin: the payload of its HSR call, in
/// the HSR ABI's encoding (docs/PLUGIN_ARCHITECTURE.md, Delivery). It never
/// carries Harmony data: a hook says what happened, and the plugin reads what
/// it needs itself.
public struct PluginRunNotice: Codable, Sendable, Equatable {
  /// The run's id, the same on every attempt: a plugin keys its work on it.
  public var run: String
  /// `hook` or `plugin` (a timer's run, such as a delayed run).
  public var kind: String
  /// From 1.
  public var attempt: Int64
  /// When the run was created, in milliseconds since 1970.
  public var at: Int64
  /// A hook run's hook and event, and the event's fields.
  public var hook: String?
  public var event: String?
  public var page: String?
  public var version: Int64?
  public var change: String?
  /// A timer's payload: the App's own bytes.
  public var payload: Data?
  /// A timer's id.
  public var timer: String?

  public init(_ run: ScheduledRunRecord, attempt: Int64) {
    self.run = run.run
    self.kind = run.kind.rawValue
    self.attempt = attempt
    self.at = run.created
    self.hook = run.hook
    self.event = run.event
    self.page = run.page
    self.version = run.version
    self.change = run.change
    self.payload = run.payload
    self.timer = run.timer
  }
}
