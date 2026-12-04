import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Settings for how the app behaves on this device and account.
struct GeneralSettingsView: View {
  @Environment(DeviceSettings.self) private var settings
  @Environment(AppModel.self) private var app
  @Environment(\.showBanner) private var showBanner
  @Environment(BrowserStore.self) private var browser: BrowserStore?
  @State private var confirmingAccess = false
  @AppStorage("browser.openAI") private var openAI = false
  @State private var edit: PreferenceEdit?
  @State private var pendingSyncChoice: Bool?
  @State private var saving = false

  var body: some View {
    @Bindable var settings = settings
    AlightSettingsPage {
      if !Platform.isPhone {
        if let browser {
          AlightSettingsSection(footer: "Guard asks before every browser action. Full Access allows scripts to read and change web pages until this window leaves the foreground.") {
            AlightSettingsRow("Window ID", systemImage: "macwindow") {
              Text(browser.window).textSelection(.enabled)
            }
            Toggle("Full Access", isOn: Binding(
              get: { browser.fullAccess },
              set: { if $0 { confirmingAccess = true } else { browser.fullAccess = false } }
            ))
            .confirmationDialog("Allow agents to control this browser?", isPresented: $confirmingAccess) {
              Button("Allow Full Access", role: .destructive) { browser.fullAccess = true }
              Button("Cancel", role: .cancel) { confirmingAccess = false }
            }
          }
        }
        AlightSettingsSection {
          Picker("Open in", selection: $openAI) {
            Text("Browser").tag(false)
            Text("HarmonyAI").tag(true)
          }
        }
      }
      AlightSettingsSection(
        footer: "Taps when the sidebar opens, a temporary chat starts or ends, and a reply finishes, wherever you are in the app."
      ) {
        Toggle(isOn: $settings.haptics) {
          AlightSettingsLabel("Haptics", systemImage: "iphone.radiowaves.left.and.right")
        }
      }
      AlightSettingsSection(footer: "After an idle Work turn, sync its folder on the selected computer. This setting follows your account.") {
        Toggle(isOn: Binding(
          get: { pendingSyncChoice ?? app.preferences.preferences?.autoSyncWorkspaces ?? false },
          set: { choice in
            pendingSyncChoice = choice
            edit = PreferenceEdit(.autoSyncWorkspaces(choice))
          }
        )) {
          AlightSettingsLabel("Sync Work folders automatically", systemImage: "arrow.triangle.2.circlepath")
        }
        .disabled(!app.preferences.isSynced || saving)
      }
    }
    .navigationTitle("General")
    .task(id: edit) {
      guard let edit else { return }
      saving = true
      app.preferences.dismissFailure()
      await edit.apply(to: app.preferences)
      if let failure = app.preferences.failure {
        showBanner(.error("Couldn't change automatic Work sync: \(failure.localizedDescription)"))
        app.preferences.dismissFailure()
      }
      pendingSyncChoice = nil
      saving = false
    }
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
