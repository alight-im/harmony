import AlightAccountUI
import AlightUIOutsiderUI
import SwiftUI

/// Only an unverified selection needs this screen. A verified local owner
/// opens the chat list directly, even when the network is unavailable.
struct AccountLinkingView: View {
  let profile: DeviceAccountProfile
  @Environment(DeviceSettings.self) private var settings
  @Environment(SessionManager.self) private var session
  @Environment(\.colorScheme) private var scheme
  @State private var signingIn = false
  @State private var choosing = false

  var body: some View {
    Group {
      if session.linkFailure == nil {
        LocalOpeningProgress()
      } else {
        ViewThatFits(in: .vertical) {
          actions
          ScrollView { actions }
        }
        .padding(.horizontal, 28)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .alightSurface(.page)
    .tint(Color.primary)
    .sheet(isPresented: $choosing) {
      NavigationStack {
        AlightAccountSwitcher(account: DeviceAccount.device.client)
          .accountPicture { subject, name in
            SavedAccountPicture(subject: subject, name: name, base: ServerEndpoint(settings).filesBase)
          }
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Close", systemImage: "xmark") { choosing = false }
                .labelStyle(.iconOnly)
            }
          }
      }
      .tint(Color.primary)
    }
    .sheet(isPresented: $signingIn) {
      AlightSignInPage(
        wordmark: "HarmonyAI", headline: "Sign In Again", subtitle: "",
        closable: true, account: DeviceAccount.device.client
      ) { _ in signingIn = false }
      .tint(Color.primary)
    }
  }

  private var actions: some View {
    let signIn = session.needsSignIn && profile.organization == nil
    return VStack(spacing: 0) {
      Image(systemName: session.needsSignIn ? "person.crop.circle" : "wifi.slash")
        .font(.system(size: 36, weight: .medium))
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
        .padding(.bottom, 20)
      Text(session.needsSignIn ? "Sign In Required" : "Can’t Connect")
        .font(.title2.bold())
        .accessibilityAddTraits(.isHeader)
      Text(profile.displayName)
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.top, 6)
      Button {
        if signIn { signingIn = true } else { session.retryLink() }
      } label: {
        Text(signIn ? "Sign In" : "Try Again")
          .font(.body.weight(.semibold))
          .foregroundStyle(scheme == .dark ? Color.black : Color.white)
          .padding(.horizontal, 30)
          .frame(minHeight: 50)
          .background(scheme == .dark ? Color.white : Color.black, in: Capsule())
      }
      .buttonStyle(.plain)
      .padding(.top, 28)
      Button("Switch Account") { choosing = true }
        .buttonStyle(.plain)
        .font(.callout.weight(.medium))
        .frame(minHeight: 48)
        .padding(.top, 6)
    }
    .multilineTextAlignment(.center)
    .padding(.vertical, 24)
    .frame(maxWidth: .infinity)
  }
}
