import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// The signed-in app: the sidebar and the main surface.
///
/// Reads ``AppModel``, ``SessionManager``, ``DeviceSettings`` and
/// ``DockedComposerMetrics`` from the environment.
struct ShellView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    ExpandingSidebarShellView()
      // Touch navigation opens on Home; desktop opens its conversation surface.
      .task {
        guard model.route == nil else { return }
        if Platform.isTouchDevice { model.select(.home) } else { model.startNewConversation() }
      }
      #if os(iOS)
        .task { await KeyboardSchemeRepair.follow() }
      #endif
  }
}
