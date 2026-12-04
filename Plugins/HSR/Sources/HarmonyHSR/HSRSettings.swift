// HSR script SDK: account settings available to Work scripts.

extension HSR {
  /// The account's settings.
  public static var settings: HSRSettings { HSRSettings() }
}

/// Account preferences exposed to a Work script.
public struct HSRNavigationLayout: Codable, Equatable, Sendable {
  public var order: [String]
  public var pins: [String]

  public init(order: [String], pins: [String]) {
    self.order = order
    self.pins = pins
  }
}

public struct HSRSettings: Sendable {
  /// Whether a completed, idle Work turn automatically syncs its folder.
  public func autoSyncWorkspaces() throws -> Bool {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.autoSyncWorkspaces", request: HSRPackageRequest(), as: Bool.self)
  }

  /// Enables or disables automatic Work folder sync for the account.
  public func setAutoSyncWorkspaces(_ enabled: Bool) throws {
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.setAutoSyncWorkspaces", request: enabled, as: Bool.self)
  }

  /// More destination IDs and pinned tabs in display order. Empty arrays use defaults.
  public func navigationLayout() throws -> HSRNavigationLayout {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.navigationLayout", request: HSRPackageRequest(), as: HSRNavigationLayout.self)
  }

  /// Use app/<id> for installed apps. Pin up to two built-in destinations.
  public func setNavigationLayout(_ layout: HSRNavigationLayout) throws {
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.setNavigationLayout", request: layout, as: Bool.self)
  }
}
