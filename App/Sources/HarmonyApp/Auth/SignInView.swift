import AlightAccountUI
import AlightUIOutsiderUI
import SwiftUI

/// Harmony's sign-in: the default Alight sign-in page, with the Alight
/// environment in its top right menu. It signs the device in to its Alight
/// Account, so someone already signed in to another Alight app never sees
/// it; ``SessionManager`` follows the account and links it to the person's
/// Harmony account.
struct SignInView: View {
  @Environment(SessionManager.self) private var session
  @AppStorage(Self.environmentKey) private var storedEnvironment = AlightEnvironment.default.storageValue

  /// Where the chosen environment is kept.
  static let environmentKey = "alight.environment"

  var body: some View {
    AlightSignInPage(
      wordmark: "HarmonyAI",
      headline: "Every model.\nOne place to think.",
      subtitle: "A powerful harness for the best models. Chat, remember, and get real work done.",
      environment: environment,
      account: DeviceAccount.device.client
    ) { _ in
      // `SessionManager.followAccount()` sees the new account and links it.
    } footer: {
      if let previous = session.previousEmail {
        Text("Harmony now signs in with Alight Account. Sign in or create one with \(previous) to keep your conversations.")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .padding(.top, 6)
      }
    }
  }

  /// The stored environment, as the menu's selection.
  private var environment: Binding<AlightEnvironment> {
    Binding(
      get: { AlightEnvironment(storageValue: storedEnvironment) },
      set: { storedEnvironment = $0.storageValue })
  }
}
