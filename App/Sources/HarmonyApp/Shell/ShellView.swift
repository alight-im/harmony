import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The signed-in app: the sidebar and the main surface.
///
/// Reads ``AppModel``, ``SessionManager``, ``DeviceSettings`` and
/// ``ToastCenter`` from the environment.
struct ShellView: View {
  @Environment(AppModel.self) private var model
  @State private var composerMetrics = DockedComposerMetrics()

  var body: some View {
    ExpandingSidebarShellView()
      .environment(composerMetrics)
      .toastOverlay()
      // With no route yet, the shell opens on a new chat.
      .task {
        if model.route == nil { model.startNewConversation() }
      }
      #if os(iOS)
        .task { await KeyboardSchemeRepair.follow() }
      #endif
  }
}
