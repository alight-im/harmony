import ClerkKit
import Foundation
import Observation

/// Who is signed in, through Clerk. The Clerk session token is the app's
/// credential for the sync connection.
@MainActor
@Observable
final class SessionManager {
  /// Where sign-in stands.
  enum State: Equatable {
    case restoring
    case signedOut
    case signedIn(HarmonyUser)
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    remembered = HarmonyUser(remembered: defaults.dictionary(forKey: Self.rememberedKey))
    // Clerk's development telemetry batches and sends events from the main
    // actor; Harmony has no use for it.
    Clerk.configure(
      publishableKey: Constants.clerkPublishableKey,
      options: .init(telemetryEnabled: false, keychainConfig: .init(service: Self.keychainService))
    )
  }

  #if os(macOS)
    /// On macOS the session lives in the login keychain, where each item
    /// trusts only the app that created it. The old app shares this bundle
    /// identifier, and its items under that name ask for the keychain
    /// password whenever this app reads them; a service of its own gives
    /// this app items it created, which every later build is trusted with.
    private static let keychainService = "ai.sunday.harmony.session"
  #else
    private static let keychainService = Bundle.main.bundleIdentifier ?? ""
  #endif

  private let defaults: UserDefaults
  private static let rememberedKey = "session.user"

  /// The account signed in when the app last ran. Until Clerk has loaded,
  /// it is taken as signed in, so the app opens on its local data at once
  /// instead of waiting on the network; Clerk's answer replaces it.
  private var remembered: HarmonyUser?

  var state: State {
    let clerk = Clerk.shared
    if let user = clerk.user { return .signedIn(HarmonyUser(clerk: user)) }
    if clerk.isLoaded { return .signedOut }
    return remembered.map(State.signedIn) ?? .restoring
  }

  /// Keeps the remembered account in step with ``state``; call it whenever
  /// the state changes.
  func remember() {
    guard Clerk.shared.isLoaded || Clerk.shared.user != nil else { return }
    let user = Clerk.shared.user.map(HarmonyUser.init(clerk:))
    guard user != remembered else { return }
    remembered = user
    if let user { defaults.set(user.rememberedFields, forKey: Self.rememberedKey) }
    else { defaults.removeObject(forKey: Self.rememberedKey) }
  }

  /// The signed-in user's id, which is also the owner of every row.
  var userId: String? {
    if case .signedIn(let user) = state { user.id } else { nil }
  }

  /// Every account signed in on this device, the active one included.
  var accounts: [SignedInAccount] {
    Clerk.shared.auth.sessions.compactMap { session in
      guard session.status == .active, let user = session.user else { return nil }
      return SignedInAccount(sessionId: session.id, user: HarmonyUser(clerk: user))
    }
  }

  /// The active session's id.
  var activeSessionId: String? { Clerk.shared.session?.id }

  /// Makes another signed-in account the active one.
  func switchTo(sessionId: String) async throws {
    try await Clerk.shared.auth.setActive(sessionId: sessionId)
  }

  /// Signs the active account out; another signed-in account takes over.
  ///
  /// - Throws: Clerk's error when signing out, or switching accounts, fails.
  func signOut() async throws {
    try await signOut(sessionId: activeSessionId)
  }

  /// Signs `sessionId` out; when it was the active one, another account takes over.
  ///
  /// - Throws: Clerk's error when signing out, or switching accounts, fails.
  func signOut(sessionId: String?) async throws {
    let wasActive = sessionId == activeSessionId
    try await Clerk.shared.auth.signOut(sessionId: sessionId)
    if wasActive, let next = accounts.first(where: { $0.sessionId != sessionId }) {
      try await switchTo(sessionId: next.sessionId)
    }
  }

  /// A fresh session token for the sync connection.
  ///
  /// - Throws: ``SessionError/signedOut`` when nobody is signed in.
  func token() async throws -> String {
    // A launch on the remembered account asks before Clerk has loaded.
    if !Clerk.shared.isLoaded {
      for await loaded in Observations({ Clerk.shared.isLoaded }) where loaded { break }
    }
    guard Clerk.shared.session != nil, let token = try await Clerk.shared.auth.getToken() else {
      throw SessionError.signedOut
    }
    return token
  }
}

/// Why ``SessionManager/token()`` has no token.
enum SessionError: Error {
  case signedOut
}

/// One account signed in on this device.
struct SignedInAccount: Identifiable {
  let sessionId: String
  let user: HarmonyUser
  var id: String { sessionId }
}
