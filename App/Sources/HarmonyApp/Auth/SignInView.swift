import HarmonyUI
import SwiftUI

/// Harmony's sign-in screen: the device's Alight Account. Someone already
/// signed in to another Alight app never sees it.
struct SignInView: View {
  @Environment(SessionManager.self) private var session

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("HarmonyAI")
          .font(.system(.title, design: .serif).weight(.bold))
        Spacer()
      }
      Spacer()
      Text("Every model.\nOne place to think.")
        .font(.system(size: 38, weight: .regular, design: .serif))
        .multilineTextAlignment(.center)
        .lineSpacing(2)
      Text("A powerful harness for the best models. Chat, remember, and get real work done.")
        .font(.body)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(.top, 14)
      if let previous = session.previousEmail {
        Text("Harmony now signs in with Alight Account. Sign in or create one with \(previous) to keep your conversations.")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .padding(.top, 18)
      }
      Spacer()
      AlightAccountSignInForm(suggestedEmail: session.previousEmail)
    }
    .padding(.horizontal, 24)
    .padding(.top, 24)
    .padding(.bottom, 16)
    .frame(maxWidth: 440)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.harmonySystemBackground)
  }
}
