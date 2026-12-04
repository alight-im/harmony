#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// A delayed run of the current App's plugin that has not fired yet
/// (PLUGIN_ARCHITECTURE.md, Delayed runs).
public struct HSRTimer: Codable, Sendable, Equatable {
  /// Its id, as `schedule` answered it.
  public var timer: String
  public var operation: String
  /// When it fires, in milliseconds since 1970.
  public var due: Int64

  public init(timer: String, operation: String, due: Int64) {
    self.timer = timer
    self.operation = operation
    self.due = due
  }
}

/// A delayed run request, in a call.
public struct HSRRunSchedule: Codable, Sendable {
  public var timer: String
  /// From now, in milliseconds.
  public var delay: Int64
  public var operation: String
  public var payload: Data?

  public init(timer: String, delay: Int64, operation: String, payload: Data?) {
    self.timer = timer
    self.delay = delay
    self.operation = operation
    self.payload = payload
  }
}

/// A timer's id, in a call.
public struct HSRTimerID: Codable, Sendable {
  public var timer: String
  public init(timer: String) { self.timer = timer }
}

/// Delayed runs of the current App's plugin, on Harmony's scheduler
/// (PLUGIN_ARCHITECTURE.md, Delayed runs; SCHEDULER.md).
public struct HSRRunStore: Sendable {
  private let appID: String?

  init(appID: String?) { self.appID = appID }

  /// Runs `operation` of this App's plugin `seconds` from now (0 to 30
  /// days), on the account's online computer seen most recently, with
  /// `payload` (at most 64 KiB) back in its `HSRPluginRunNotice`. It runs at
  /// least once, even across a server restart. Answers the run's timer id.
  public func schedule(after seconds: Double, operation: String, payload: Data? = nil) throws -> String {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    let timer = UUID().uuidString.lowercased()
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "runs.schedule",
      request: HSRRunSchedule(
        timer: timer, delay: Int64((seconds * 1_000).rounded()), operation: operation, payload: payload),
      appID: appID, as: Bool.self)
    return timer
  }

  /// Cancels a delayed run that has not fired; answers whether it did.
  public func cancel(_ timer: String) throws -> Bool {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    return try HSRRemoteCall.call(
      plugin: "HSR", operation: "runs.cancel", request: HSRTimerID(timer: timer), appID: appID, as: Bool.self)
  }

  /// This App's delayed runs that have not fired, soonest first.
  public func list() throws -> [HSRTimer] {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    return try HSRRemoteCall.call(
      plugin: "HSR", operation: "runs.list", request: HSRNoArguments(), appID: appID, as: [HSRTimer].self)
  }
}

extension HSR {
  /// Delayed runs of the current App's plugin (PLUGIN_ARCHITECTURE.md,
  /// Delayed runs).
  public static var runs: HSRRunStore { HSRRunStore(appID: HSRPluginContext.appID) }
}
