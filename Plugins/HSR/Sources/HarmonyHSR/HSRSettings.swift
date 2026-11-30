// HSR script SDK: account settings available to Work scripts.

extension HSR {
  /// The account's settings.
  public static var settings: HSRSettings { HSRSettings() }
}

/// Reads and changes the account's automatic Work folder sync preference.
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
}
