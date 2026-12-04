import HarmonyCore

/// The account's Apps and the catalog (PLUGIN_ARCHITECTURE.md, The Plugins
/// page). Changing them is with the other mutations.
extension HarmonyConnection {
  /// The account's Apps, then the catalog's Apps it does not have.
  public nonisolated func apps() -> LiveQuery<[AppListing]> {
    LiveQuery(connection: self, name: .apps, arguments: NoArguments())
  }

  /// The Apps as this device last had them, without waiting for the server;
  /// nil before the first sync.
  public nonisolated func localApps() async throws -> [AppListing]? {
    try await apps().localValue()
  }
}
