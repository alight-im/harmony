import AlightAccountUI
import AlightUIOutsiderUI
import SwiftUI

/// A failed selection stays locked until Harmony verifies an owner. The
/// other saved accounts are available immediately, even during an outage.
struct AccountLinkingView: View {
  let profile: DeviceAccountProfile
  @Environment(SessionManager.self) private var session
  @State private var signingIn = false

  var body: some View {
    if let failure = session.linkFailure {
      AlightAccountSwitcher(
        account: DeviceAccount.device.client, app: "HarmonyAI", message: failure,
        retry: session.retryLink, signIn: profile.organization == nil ? { signingIn = true } : nil
      )
      .sheet(isPresented: $signingIn) {
        AlightSignInPage(
          wordmark: "HarmonyAI", headline: "Sign In Again",
          subtitle: "Use your Alight Account to open Harmony.",
          closable: true, account: DeviceAccount.device.client
        ) { _ in signingIn = false }
      }
    } else {
      ProgressView("Opening Harmony as \(profile.displayName)…")
        .tint(Color.primary)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alightSurface(.page)
    }
  }
}
