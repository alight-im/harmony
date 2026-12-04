import HarmonyCore
import HarmonyClient
import AlightAccountUI
import AlightUI
import SwiftUI

/// The window's content: sign-in when the device has no Alight Account, the
/// linking view while the server finds a new device account's Harmony
/// account, and the app once the device's account selection has been verified.
struct RootView: View {
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings

  var body: some View {
    Group {
      switch session.state {
      case .restoring:
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .alightSurface(.page)
      case .signedOut:
        SignInView()
      case .linking(let profile):
        AccountLinkingView(profile: profile)
      case .signedIn(let user):
        // A new palette redraws the window: the color tokens resolve it when drawn.
        SignedInRoot(user: user).id(user.subject ?? user.id)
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
