#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// What Harmony hands an App's plugin when it runs it on its own: the
/// payload of a hook's or a delayed run's call (PLUGIN_ARCHITECTURE.md,
/// Delivery). A hook's notice says what happened and never carries the data:
/// read it with `HSR.pages.read(notice.page)`. `run` is the same on every
/// attempt, so key the work on it: a run can arrive twice.
public struct HSRPluginRunNotice: Codable, Sendable, Equatable {
  public var run: String
  /// `hook` or `plugin` (a delayed run).
  public var kind: String
  /// From 1.
  public var attempt: Int64
  /// When the run was made, in milliseconds since 1970.
  public var at: Int64
  /// A hook's id and event (`page.updated`).
  public var hook: String?
  public var event: String?
  /// A page event's page, its version, and `created`, `updated` or `deleted`.
  public var page: String?
  public var version: Int64?
  public var change: String?
  /// A delayed run's payload, as given to `HSR.runs.schedule`.
  public var payload: Data?
  /// A delayed run's timer id.
  public var timer: String?

  /// The notice in a plugin operation's request payload.
  public static func decode(from payload: Data) throws -> HSRPluginRunNotice {
    try HSRWire.decode(HSRPluginRunNotice.self, from: payload)
  }
}
