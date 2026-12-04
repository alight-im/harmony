import HarmonyCore
import HarmonyClient
import AlightAccountUI
import AlightUIOutsiderUI
import SwiftUI

/// The window's content: sign-in when the device has no Alight Account, the
/// linking view while the server finds a new device account's Harmony
/// account, and the app once the selected account's owner is known.
struct RootView: View {
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  @Environment(\.scenePhase) private var phase
  @State private var accounts = AlightAccountMenu(account: DeviceAccount.device.client)
  @State private var pictures = SavedAccountPictures()

  private struct PictureSelection: Equatable {
    let base: URL
    let subjects: [String]
    let owner: String?
  }

  var body: some View {
    let base = ServerEndpoint(settings).filesBase
    let request = session.linkRequest(base: base)
    Group {
      switch session.state(on: base) {
      case .restoring:
        LocalOpeningProgress()
      case .signedOut:
        SignInView()
      case .linking(let profile):
        AccountLinkingView(profile: profile)
      case .signedIn(let user):
        SignedInRoot(user: user).id(user.request)
      }
    }
    // After a password sign-in or a new Alight Account, offer a passkey once.
    .alightAccountPasskeyOffer(account: DeviceAccount.device.client)
    .onChange(of: session.state, initial: true) {
      if case .signedIn = session.state { ClerkKeychainItems.removeOnce(defaults: .standard) }
    }
    .environment(accounts)
    .environment(pictures)
    .task(id: phase == .background) {
      if phase != .background { await accounts.follow() }
    }
    .task(id: PictureSelection(base: base, subjects: accounts.subjects, owner: session.userId)) {
      await pictures.prepare(subjects: accounts.subjects, base: base)
    }
    .task { await session.followAccount() }
    .onChange(of: phase) { _, phase in
      if phase == .active { Task { await session.resume() } }
    }
    .task(id: request) {
      guard let request else { return }
      await session.link(request)
    }
    #if os(iOS)
      // Views that appear while the keyboard is already up read it from here.
      .task { await KeyboardVisibility.shared.followShows() }
      .task { await KeyboardVisibility.shared.followChanges() }
      .task { await KeyboardVisibility.shared.followHides() }
    #endif
    #if os(macOS)
      .preferredColorScheme(settings.themeMode.preferredColorScheme)
    #else
      .modifier(WindowStyleModifier(mode: settings.themeMode))
    #endif
  }
}
