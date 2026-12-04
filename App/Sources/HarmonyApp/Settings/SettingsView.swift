import AlightUIInternalUI
import AlightUIOutsiderUI
import AlightAccountUI
import HarmonyCore
import SwiftUI

/// The Settings stack keeps account navigation independent of profile updates. Who is signed
/// in, what shapes Harmony's replies, the account, the appearance, the app's
/// settings, the version and signing out.
///
/// Usage, plans, tunnel and developer data have no source in `HarmonyClient`
/// yet, so those pages show stubbed values.
struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  let onClose: () -> Void
  private enum Destination: Hashable { case switchAccount }
  @State private var path: [Destination] = []

  var body: some View {
    NavigationStack(path: $path) {
      AlightSettingsPage("Settings") {
        sections
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark", action: onClose)
            .keyboardShortcut(.cancelAction)
        }
      }
      .navigationDestination(for: Destination.self) { _ in
        if case .signedIn(let user) = session.state {
          AlightAccountSwitcher(account: DeviceAccount.device.client)
            .accountPicture { subject, name in
              if subject == user.request.subject {
                ProfilePicture(name: name, size: 40)
              } else {
                SavedAccountPicture(subject: subject, name: name, base: user.request.base)
              }
            }
        }
      }
    }
    .task {
      async let plans: Void = model.planStore.load()
      if model.user.organization == nil { await model.passkeys.prepare() }
      await plans
    }
  }

  @ViewBuilder private var sections: some View {
    @Bindable var settings = settings
    if case .signedIn(let user) = session.state {
      SettingsProfileHeader(user: user)
      AlightSettingsSection("Accounts") {
        NavigationLink {
          AccountDetails(user: user)
        } label: {
          AlightSettingsRow("Account", systemImage: user.organization == nil ? "person.circle" : "building.2.crop.circle") {
            HStack(spacing: 6) {
              Text(user.displayName)
              if let badge = AccountDetails.badge(for: model.account?.plan) {
                Text(badge)
                  .font(.caption2.weight(.semibold))
                  .padding(.horizontal, 6)
                  .padding(.vertical, 1)
                  .overlay { Capsule().stroke(.secondary) }
              }
            }
            .foregroundStyle(.secondary)
          }
        }
        NavigationLink(value: Destination.switchAccount) {
          AlightSettingsRow("Switch Account", systemImage: "person.2.circle") { EmptyView() }
        }
      }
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
        ConnectionRow()
        if user.organization == nil {
          AlightSettingsLink("Passkeys", systemImage: "person.badge.key") {
            AlightSettingsPage("Passkeys") {
              AlightAccountPasskeysSection(model: model.passkeys)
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
