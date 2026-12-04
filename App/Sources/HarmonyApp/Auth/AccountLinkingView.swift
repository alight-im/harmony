import AlightAccountUI
import SwiftUI

/// A slow owner lookup must leave saved accounts and Add Account available.
/// The switcher stays mounted while the selected account retries.
struct AccountLinkingView: View {
  let profile: DeviceAccountProfile
  @Environment(DeviceSettings.self) private var settings
  @Environment(SessionManager.self) private var session
  @State private var signingIn = false

  var body: some View {
    NavigationStack {
      AlightAccountSwitcher(
        account: DeviceAccount.device.client,
        message: status,
        verifying: session.linkFailure == nil,
        retry: { session.retryLink() },
        signIn: session.needsSignIn && profile.organization == nil ? { signingIn = true } : nil
      )
      .accountPicture { subject, name in
        SavedAccountPicture(subject: subject, name: name, base: ServerEndpoint(settings).filesBase)
      }
    }
    .tint(Color.primary)
    .sheet(isPresented: $signingIn) {
      AlightSignInPage(
        wordmark: "HarmonyAI", headline: "Sign In Again", subtitle: "",
        closable: true, account: DeviceAccount.device.client
      ) { _ in signingIn = false }
      .tint(Color.primary)
    }
  }

  private var status: String {
    switch session.linkFailure {
    case nil: "Connecting…"
    case .unavailable: "Offline · Reconnecting…"
    case .rejected: "Sign in again or choose another account."
    }
  }
}
