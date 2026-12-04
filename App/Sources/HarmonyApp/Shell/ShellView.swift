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
      // With no route yet, the shell opens on a new chat.
      .task {
        if model.route == nil { model.startNewConversation() }
      }
      #if os(iOS)
        .task { await KeyboardSchemeRepair.follow() }
      #endif
  }
}
