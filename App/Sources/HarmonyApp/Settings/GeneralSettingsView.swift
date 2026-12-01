import SwiftUI

/// Settings for how the app behaves on this device.
struct GeneralSettingsView: View {
  @Environment(DeviceSettings.self) private var settings

  var body: some View {
    @Bindable var settings = settings
    SettingsPage {
      SettingsCard(
        footer: "Taps when the sidebar opens, a temporary chat starts or ends, and a reply finishes, wherever you are in the app."
      ) {
        Toggle(isOn: $settings.haptics) {
          SettingsLabel(systemImage: "iphone.radiowaves.left.and.right", title: "Haptics")
        }
      }
    }
    .navigationTitle("General")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
