import AlightUIInternalUI
import AlightUIOutsiderUI
import AlightAccountUI
import SwiftUI

/// Settings, shown as a sheet (AlightUI's ``AlightSettings``): who is signed
/// in, what shapes Harmony's replies, the account, the appearance, the app's
/// settings, the version and signing out.
///
/// Usage, plans, tunnel and developer data have no source in `HarmonyClient`
/// yet, so those pages show stubbed values.
struct SettingsView: View {
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  let onClose: () -> Void

  var body: some View {
    @Bindable var settings = settings
    AlightSettings(onClose: onClose) {
      if case .signedIn(let user) = session.state {
        SettingsProfileHeader(user: user)
      }

      AlightSettingsSection("Customize Harmony") {
        AlightSettingsLink("Personalization", systemImage: "face.smiling") {
          PersonalizationSettingsView()
        }
        AlightSettingsLink("Memory", systemImage: "book") {
          MemoryPage()
        }
        AlightSettingsLink("Models", systemImage: "cpu") {
          ModelSettingsView()
        }
        AlightSettingsLink("Model logins", systemImage: "key") {
          ModelLoginsView()
        }
        AlightSettingsLink("Code Review", systemImage: "checkmark.seal") {
          CodeReviewSettingsView()
        }
      }

      AlightSettingsSection("Account") {
        if case .signedIn(let user) = session.state {
          AlightSettingsRow("Email", systemImage: "envelope") {
            Text(user.email ?? "—")
          }
          ConnectionRow()
          AlightSettingsLink("Alight Accounts", systemImage: "person.2", subtitle: user.displayName) {
            AlightAccountSwitcher(account: DeviceAccount.device.client)
          }
          if user.organization == nil {
            AlightSettingsLink("Passkeys", systemImage: "person.badge.key") {
              AlightSettingsPage("Passkeys") {
                AlightAccountPasskeysSection(account: DeviceAccount.device.client)
              }
            }
          }
        }
        AlightSettingsLink("Plan", systemImage: "plus.app") {
          PlansView()
        }
        AlightSettingsLink("Usage and limits", systemImage: "chart.line.uptrend.xyaxis") {
          UsageDetailView()
        }
      }

      AlightSettingsAppearanceSection(theme: $settings.themeMode) {
        Picker(selection: $settings.messageDensity) {
          ForEach(MessageDensity.allCases) { density in
            Text(density.rawValue.capitalized).tag(density)
          }
        } label: {
          AlightSettingsLabel("Message density", systemImage: "text.alignleft")
        }
      }

      AlightSettingsSection("App settings") {
        AlightSettingsLink("General", systemImage: "gearshape") {
          GeneralSettingsView()
        }
        AlightSettingsLink("Server", systemImage: "network") {
          ServerSettingsView()
        }
        AlightSettingsLink("Tunnel", systemImage: "point.3.connected.trianglepath.dotted") {
          TunnelSettingsView()
        }
        AlightSettingsLink("Data controls", systemImage: "person.badge.shield.checkmark") {
          DataControlsView()
        }
        AlightSettingsLink("Developer", systemImage: "wrench.and.screwdriver") {
          DeveloperSettingsView()
        }
      }

      AlightSettingsAboutSection()

      AlightSettingsSignOutSection("Log Out", footer: "Signs this device out of your Alight Account, in every Alight app.") {
        await session.signOut()
      }
    }
  }
}
