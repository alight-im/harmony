import Foundation

/// Arguments of `harmony-plugin-hook-save`: one of an App's hooks as it
/// should be (docs/PLUGIN_ARCHITECTURE.md, Hooks).
public struct PluginHookSave: Codable, Sendable, Equatable {
  public var app: String
  public var hook: String
  public var event: PluginHookEvent
  public var operation: String
  /// For page events, the one page watched; nil for every page.
  public var page: String?
  public var at: Int64

  public init(app: String, hook: String, event: PluginHookEvent, operation: String, page: String? = nil, at: Int64) {
    self.app = app
    self.hook = hook
    self.event = event
    self.operation = operation
    self.page = page
    self.at = at
  }
}

/// Arguments of `harmony-plugin-hook-delete`, and of `harmony-plugin-hooks`
/// and `harmony-timers` with only `app`.
public struct PluginHookTarget: Codable, Sendable, Equatable {
  public var app: String
  public var hook: String?

  public init(app: String, hook: String? = nil) {
    self.app = app
    self.hook = hook
  }
}

/// Arguments of `harmony-plugin-run-schedule`: a delayed plugin run
/// (docs/PLUGIN_ARCHITECTURE.md, Delayed runs).
public struct PluginRunSchedule: Codable, Sendable, Equatable {
  /// The timer's id, made by the caller.
  public var timer: String
  public var app: String
  public var operation: String
  /// From now, in milliseconds, 0 to 30 days.
  public var delay: Int64
  /// The App's own bytes, at most 64 KiB.
  public var payload: Data?
  public var at: Int64

  public init(timer: String, app: String, operation: String, delay: Int64, payload: Data? = nil, at: Int64) {
    self.timer = timer
    self.app = app
    self.operation = operation
    self.delay = delay
    self.payload = payload
    self.at = at
  }
}

/// Arguments of `harmony-plugin-run-cancel`.
public struct PluginRunCancel: Codable, Sendable, Equatable {
  public var app: String
  public var timer: String

  public init(app: String, timer: String) {
    self.app = app
    self.timer = timer
  }
}
