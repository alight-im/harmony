import AlightUIOutsiderUI
import HarmonyClient
import SwiftUI

/// The sync connection's status, so offline and syncing are visible.
struct ConnectionRow: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let summary = ConnectionSummary(state: model.connectionState, isSynced: model.preferences.isSynced)
    AlightSettingsRow("Connection",
      systemImage: summary.isOffline ? "icloud.slash" : "checkmark.icloud",
      subtitle: summary.detail
    ) {
      if summary.isBusy {
        ProgressView()
      } else {
        Text(summary.title)
      }
    }
  }
}
