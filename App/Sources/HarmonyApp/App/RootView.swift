import HarmonyUI
import SwiftUI

/// The window's content: the launch view while Clerk restores the session,
/// sign-in when nobody is signed in, and the app once someone is.
struct RootView: View {
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings

  var body: some View {
    Group {
      switch session.state {
      case .restoring, .signedOut:
        // The sign-in screen is usable while Clerk restores its client. A
        // first launch must not wait forever on a branded launch view.
        SignInView()
      case .signedIn(let user):
        // A new palette redraws the window: the color tokens resolve it when drawn.
        SignedInRoot(user: user).id("\(user.id)-\(settings.palette.rawValue)")
      }
    }
    .onChange(of: session.state, initial: true) { session.remember() }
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
