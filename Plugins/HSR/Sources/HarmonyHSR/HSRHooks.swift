#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One of the current App's hooks (PLUGIN_ARCHITECTURE.md, Hooks).
public struct HSRHook: Codable, Sendable, Equatable {
  /// The plugin's own name for it.
  public var hook: String
  /// What it fires on: `page.updated`.
  public var event: String
  /// The operation of the App's plugin Harmony calls.
  public var operation: String
  /// For page events, the one page watched; nil for every page.
  public var page: String?

  public init(hook: String, event: String, operation: String, page: String? = nil) {
    self.hook = hook
    self.event = event
    self.operation = operation
    self.page = page
  }
}

/// The current App's hooks: Harmony calls the App's plugin when something
/// happens, with a notification that never carries data
/// (PLUGIN_ARCHITECTURE.md, Hooks).
public struct HSRHookStore: Sendable {
  private let appID: String?

  init(appID: String?) { self.appID = appID }

  /// Registers, or replaces, the hook `hook`: on `event` (`page.updated`),
  /// Harmony calls `operation` of this App's plugin with an
  /// `HSRPluginRunNotice`; `page` limits a page event to one page.
  public func register(_ hook: String, event: String = "page.updated", operation: String, page: String? = nil) throws {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "hooks.save",
      request: HSRHook(hook: hook, event: event, operation: operation, page: page), appID: appID, as: Bool.self)
  }

  /// This App's hooks.
  public func list() throws -> [HSRHook] {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    return try HSRRemoteCall.call(
      plugin: "HSR", operation: "hooks.list", request: HSRNoArguments(), appID: appID, as: [HSRHook].self)
  }

  /// Deletes the hook `hook`.
  public func remove(_ hook: String) throws {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "hooks.delete", request: HSRHookID(hook: hook), appID: appID, as: Bool.self)
  }
}

/// A hook's id, in a call.
public struct HSRHookID: Codable, Sendable {
  public var hook: String
  public init(hook: String) { self.hook = hook }
}

extension HSR {
  /// The current App's hooks (PLUGIN_ARCHITECTURE.md, Hooks).
  public static var hooks: HSRHookStore { HSRHookStore(appID: HSRPluginContext.appID) }
}
