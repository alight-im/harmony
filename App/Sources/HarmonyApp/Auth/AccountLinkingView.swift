import AlightAccountUI
import HarmonyClient
import SwiftUI

/// Verifying a selection is part of opening the local account. Present
/// the switcher only when the user explicitly chooses to change accounts.
struct AccountLinkingView: View {
  let profile: DeviceAccountProfile
  @Environment(DeviceSettings.self) private var settings
  @Environment(SessionManager.self) private var session
  @State private var signingIn = false
  @State private var choosing = false
  @State private var delayed = false

  var body: some View {
    Group {
      if choosing {
        accounts
      } else if session.needsSignIn {
        VStack(spacing: 16) {
          Text(status).foregroundStyle(.secondary)
          if profile.organization == nil {
            Button("Sign In Again") { signingIn = true }.buttonStyle(.glass)
          } else {
            Button("Try Again") { session.retryLink() }.buttonStyle(.glass)
          }
          switchButton
        }
        .multilineTextAlignment(.center)
        .padding()
      } else {
        LocalOpeningProgress()
          .safeAreaInset(edge: .bottom) {
            if delayed || session.linkFailure != nil {
              VStack(spacing: 12) {
                Text(status).foregroundStyle(.secondary)
                switchButton
              }
              .padding()
            }
          }
          .task {
            do { try await Task.sleep(for: HarmonyConnection.retryDelay) } catch { return }
            delayed = true
          }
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

  private var switchButton: some View {
    Button("Switch Account") { choosing = true }
  }

  private var accounts: some View {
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
  }

  private var status: String {
    switch session.linkFailure {
    case nil: "Connecting…"
    case .unavailable: "Offline · Reconnecting…"
    case .rejected: "Sign in again or choose another account."
    }
  }
}
