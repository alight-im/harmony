import AlightAccountUI
import HarmonyUI
import SwiftUI

/// Settings, shown as a sheet: who is signed in, what shapes Harmony's
/// replies, the account, the theme, the app's settings and signing out.
///
/// Usage, plans, tunnel and developer data have no source in `HarmonyClient`
/// yet, so those pages show stubbed values.
struct SettingsView: View {
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  let onClose: () -> Void
  @State private var signOutRequest: UUID?

  var body: some View {
    @Bindable var settings = settings
    NavigationStack {
      SettingsPage {
        if case .signedIn(let user) = session.state {
          Section {
            SettingsProfileHeader(user: user)
          }
          .listRowBackground(Color.clear)
        }

        SettingsCard(title: "Customize Harmony") {
          SettingsNavRow(systemImage: "face.smiling", title: "Personalization") {
            PersonalizationSettingsView()
          }
          SettingsNavRow(systemImage: "book", title: "Memory") {
            MemoryPage()
          }
          SettingsNavRow(systemImage: "cpu", title: "Models") {
            ModelSettingsView()
          }
          SettingsNavRow(systemImage: "key", title: "Model logins") {
            ModelLoginsView()
          }
          SettingsNavRow(systemImage: "checkmark.seal", title: "Code Review") {
            CodeReviewSettingsView()
          }
        }

        SettingsCard(title: "Account") {
          if case .signedIn(let user) = session.state {
            SettingsRow(systemImage: "envelope", title: "Email") {
              Text(user.email ?? "—")
            }
            ConnectionRow()
            SettingsRow(systemImage: "person.crop.circle", title: "Alight Account") {
              Text(user.displayName)
            }
            SettingsNavRow(systemImage: "person.badge.key", title: "Passkeys") {
              SettingsPage {
                AlightAccountPasskeysSection(account: DeviceAccount.device.client)
              }
              .navigationTitle("Passkeys")
            }
          }
          SettingsNavRow(systemImage: "plus.app", title: "Plan") {
            PlansView()
          }
          SettingsNavRow(systemImage: "chart.line.uptrend.xyaxis", title: "Usage and limits") {
            UsageDetailView()
          }
        }

        SettingsCard(title: "Theme") {
          Picker(selection: $settings.themeMode) {
            ForEach(ThemeMode.allCases) { mode in
              Text(mode.rawValue.capitalized).tag(mode)
            }
          } label: {
            SettingsLabel(systemImage: "sun.max", title: "Appearance")
          }
          Picker(selection: $settings.messageDensity) {
            ForEach(MessageDensity.allCases) { density in
              Text(density.rawValue.capitalized).tag(density)
            }
          } label: {
            SettingsLabel(systemImage: "text.alignleft", title: "Message density")
          }
        }

        SettingsCard(title: "App settings") {
          SettingsNavRow(systemImage: "gearshape", title: "General") {
            GeneralSettingsView()
          }
          SettingsNavRow(systemImage: "network", title: "Server") {
            ServerSettingsView()
          }
          SettingsNavRow(systemImage: "point.3.connected.trianglepath.dotted", title: "Tunnel") {
            TunnelSettingsView()
          }
          SettingsNavRow(systemImage: "person.badge.shield.checkmark", title: "Data controls") {
            DataControlsView()
          }
          SettingsNavRow(systemImage: "wrench.and.screwdriver", title: "Developer") {
            DeveloperSettingsView()
          }
        }

        SettingsCard(title: "About") {
          SettingsRow(systemImage: "info.circle", title: "Version") {
            Text(Self.version)
          }
        }

        SettingsCard(footer: "Signs this device out of your Alight Account, in every Alight app.") {
          Button(role: .destructive) {
            signOutRequest = UUID()
          } label: {
            Label {
              Text("Log out")
            } icon: {
              Image(systemName: "rectangle.portrait.and.arrow.right").foregroundStyle(.red)
            }
          }
          .foregroundStyle(.red)
        }
      }
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark", action: onClose)
            .keyboardShortcut(.cancelAction)
        }
      }
      .task(id: signOutRequest) {
        guard signOutRequest != nil else { return }
        await session.signOut()
      }
    }
  }

  private static var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "—"
    let build = info?["CFBundleVersion"] as? String
    return build.map { "\(short) (\($0))" } ?? short
  }
}
