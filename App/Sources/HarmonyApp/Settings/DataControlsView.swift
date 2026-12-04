import AlightUIOutsiderUI
import SwiftUI

/// Exporting everything in the account as a zip, and deleting the account.
///
/// Stubbed: `HarmonyClient` has no export or account deletion, so both rows
/// are disabled.
struct DataControlsView: View {
  var body: some View {
    AlightSettingsPage {
      AlightSettingsSection(footer: "Export and account deletion aren't available yet.") {
        Button {
        } label: {
          AlightSettingsLabel("Export data",
            systemImage: "square.and.arrow.up",
            subtitle: "A zip of everything in your account, including files.")
        }
        .disabled(true)
        Button(role: .destructive) {
        } label: {
          Label("Delete account", systemImage: "trash").foregroundStyle(.red)
        }
        .disabled(true)
      }
    }
    .navigationTitle("Data controls")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
