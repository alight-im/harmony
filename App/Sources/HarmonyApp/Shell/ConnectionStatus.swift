import HarmonyClient
import AlightUIOutsiderUI

extension ConnectionStatus {
  /// What the connection banner says for `state`, or `nil` when the
  /// connection is live and synced.
  static func make(for state: ConnectionState, isSynced: Bool) -> ConnectionStatus? {
    switch state {
    case .idle:
      ConnectionStatus(text: "Offline", isBusy: false)
    case .connecting(let attempt):
      ConnectionStatus(text: attempt > 1 ? "Reconnecting…" : "Connecting…", isBusy: true)
    case .waiting(_, _, let reason):
      ConnectionStatus(text: reason.map { "Offline: \($0)" } ?? "Offline", isBusy: false)
    case .connected:
      isSynced ? nil : ConnectionStatus(text: "Syncing…", isBusy: true)
    }
  }
}
