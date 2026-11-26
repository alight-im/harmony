import HarmonyClient

/// What the Connection row says about the sync connection.
struct ConnectionSummary: Equatable {
  /// A short status.
  let title: String
  /// What it means for the user, or `nil`.
  let detail: String?
  /// Whether the device is working from local data only.
  let isOffline: Bool
  /// Whether the connection is still being made or the account is still syncing.
  let isBusy: Bool

  /// Summarizes the connection's state and whether the account's preferences have synced.
  init(state: ConnectionState, isSynced: Bool) {
    switch state {
    case .idle:
      self = ConnectionSummary(
        title: "Not connected", detail: "Showing what is stored on this device.", isOffline: true, isBusy: false)
    case .connecting(let attempt):
      self = ConnectionSummary(
        title: attempt > 1 ? "Reconnecting" : "Connecting",
        detail: "Showing what is stored on this device until the server answers.", isOffline: true, isBusy: true)
    case .connected:
      self = ConnectionSummary(
        title: isSynced ? "Connected" : "Syncing",
        detail: isSynced ? nil : "Settings can be changed once they have synced.", isOffline: false,
        isBusy: !isSynced)
    case .waiting(_, let delay, let reason):
      let seconds = max(Int(delay.components.seconds), 1)
      let why = reason.map { "\($0). " } ?? ""
      self = ConnectionSummary(
        title: "Offline", detail: "\(why)Trying again in \(seconds)s. Showing what is stored on this device.",
        isOffline: true, isBusy: false)
    }
  }

  private init(title: String, detail: String?, isOffline: Bool, isBusy: Bool) {
    self.title = title
    self.detail = detail
    self.isOffline = isOffline
    self.isBusy = isBusy
  }
}
