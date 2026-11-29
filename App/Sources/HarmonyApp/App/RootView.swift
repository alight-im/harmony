import HarmonyCore
import HarmonyClient
import AlightAccountUI
import HarmonyUI
import SwiftUI

/// The window's content: sign-in when the device has no Alight Account, the
/// linking view while the server finds a new device account's Harmony
/// account, and the app once someone is signed in. A remembered account opens
/// at once, before the device's account has been read.
struct RootView: View {
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings

  var body: some View {
    Group {
      switch session.state {
      case .restoring, .signedOut:
        // The sign-in screen is usable while the account is read. A first
        // launch must not wait forever on a branded launch view.
        SignInView()
          // Signed out there is no shell to draw the banners.
          .toolbarRowToastOverlay()
      case .linking(let profile):
        AccountLinkingView(profile: profile)
          .toolbarRowToastOverlay()
      case .signedIn(let user):
        // A new palette redraws the window: the color tokens resolve it when drawn.
        SignedInRoot(user: user).id(user.id)
      }
    }
    // After a password sign-in or a new Alight Account, offer a passkey once.
    .alightAccountPasskeyOffer(account: DeviceAccount.device.client)
    .onChange(of: session.state, initial: true) { session.remember() }
    .task { await session.followAccount() }
    .task(id: session.linkRequest(base: ServerEndpoint(settings).filesBase)) {
      guard let request = session.linkRequest(base: ServerEndpoint(settings).filesBase) else { return }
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
