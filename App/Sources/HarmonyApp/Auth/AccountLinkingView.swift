import HarmonyUI
import SwiftUI

/// Shown while the server finds the Harmony account of a device already
/// signed in to Alight Account, the first time Harmony sees it.
struct AccountLinkingView: View {
  let profile: DeviceAccountProfile
  @Environment(SessionManager.self) private var session
  @State private var signOutRequest: UUID?

  var body: some View {
    VStack(spacing: 14) {
      if let failure = session.linkFailure {
        Text(failure)
          .font(.callout)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
        Button("Use another Alight Account") { signOutRequest = UUID() }
          .font(.subheadline)
          .buttonStyle(.plain)
          .foregroundStyle(.secondary)
      } else {
        ProgressView("Opening Harmony as \(profile.displayName)…")
      }
    }
    .padding(24)
    .frame(maxWidth: 440)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.harmonySystemBackground)
    .task(id: signOutRequest) {
      guard signOutRequest != nil else { return }
      await session.signOut()
    }
  }
}
