import HarmonyCore

/// The account's plan, entitlements and windows (docs/DATA.md, Accounts).
/// The owner's changes to its own account are with the other mutations.
extension HarmonyConnection {
  /// Where the caller's account stands.
  public nonisolated func account() -> LiveQuery<AccountStanding> {
    LiveQuery(connection: self, name: .account, arguments: NoArguments())
  }

  /// The caller's context export state; nil when never recorded
  /// (docs/DATA.md, Context export).
  public nonisolated func recording() -> LiveQuery<RecordingRecord?> {
    LiveQuery(connection: self, name: .recording, arguments: NoArguments())
  }
}
