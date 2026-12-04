import Foundation
import Logging
import Observation

/// Who is signed in: the device's Alight Account, and the Harmony account the
/// server links it to. The account's access token is the app's credential
/// for the sync connection.
@MainActor
@Observable
final class SessionManager {
  /// Where sign-in stands.
  enum State: Equatable {
    case restoring
    case signedOut
    /// Signed in to Alight Account; asking the server for the Harmony account.
    case linking(DeviceAccountProfile)
    case signedIn(HarmonyUser)
  }

  init(account: DeviceAccount = .device, defaults: UserDefaults = .standard) {
    self.account = account
    self.defaults = defaults
    remembered = HarmonyUser(remembered: defaults.dictionary(forKey: Self.rememberedKey))
  }

  private let account: DeviceAccount
  private let defaults: UserDefaults
  private static let rememberedKey = "session.user"
  private static let logger = Logger(label: "harmony.session")

  /// Whether the device's account has been read since launch.
  private var loaded = false
  /// The device's Alight Account, once read.
  private var profile: DeviceAccountProfile?
  /// The Harmony account the server linked `profile` to.
  private var linked: HarmonyUser?
  /// The last verified Harmony account, restored from the local cache only
  /// after its Alight Account matches the device's current selection.
  private var remembered: HarmonyUser?
  /// Why the last link attempt failed, for the linking screen.
  private(set) var linkFailure: String?

  var state: State {
    guard loaded else { return .restoring }
    guard let profile else { return .signedOut }
    if let linked, linked.subject == profile.subject { return .signedIn(linked) }
    if let remembered, remembered.belongs(to: profile) { return .signedIn(remembered) }
    return .linking(profile)
  }

  /// The account remembered from before Alight Account, whose email the
  /// sign-in screen suggests: signing in with it keeps the person's data.
  var previousEmail: String? {
    guard let remembered, remembered.subject == nil else { return nil }
    return remembered.email
  }

  /// What the sign-in should link next: the device's account on the server
  /// at `base`; nil while there is nothing to link.
  func linkRequest(base: URL) -> LinkRequest? {
    guard let profile, linked?.subject != profile.subject else { return nil }
    return LinkRequest(subject: profile.subject, base: base)
  }

  /// Follows the device's account until cancelled: signing in or out here
  /// or in any other Alight app.
  func followAccount() async {
    for await profile in account.changes() {
      if profile != self.profile { linkFailure = nil }
      self.profile = profile
      loaded = true
      remember()
    }
  }

  /// Asks the server at `request.base` for the Harmony account the device's
  /// account signs in as, retrying while it cannot be reached.
  func link(_ request: LinkRequest) async {
    var delay = Duration.seconds(2)
    while !Task.isCancelled, let profile, profile.subject == request.subject {
      do {
        let token = try await account.accessToken(forSubject: request.subject)
        let owner = try await AccountOwnerLookup.owner(base: request.base, token: token)
        guard !Task.isCancelled, self.profile?.subject == request.subject else { return }
        linked = HarmonyUser(owner: owner, profile: profile)
        linkFailure = nil
        remember()
        ClerkKeychainItems.removeOnce(defaults: defaults)
        return
      } catch let error as AccountOwnerLookupError {
        guard !Task.isCancelled, self.profile?.subject == request.subject else { return }
        Self.logger.notice("account link failed", metadata: ["error": "\(error)"])
        linkFailure = error.message
        if case .refused = error { return }
      } catch {
        guard !Task.isCancelled, self.profile?.subject == request.subject else { return }
        Self.logger.notice("account link failed", metadata: ["error": "\(error)"])
        linkFailure = "\(error)"
        if case SessionError.signedOut = error { return }
      }
      do { try await Task.sleep(for: delay) } catch {
        Self.logger.debug("account link stopped", metadata: ["reason": "\(error)"])
        return
      }
      delay = min(delay * 2, .seconds(60))
    }
  }

  /// Keeps the remembered account in step with ``state``; call it whenever
  /// the state changes. Only a linked account, or signing out, changes it.
  func remember() {
    guard loaded else { return }
    let user: HarmonyUser?
    if profile == nil {
      user = nil
    } else if let linked, linked.subject == profile?.subject {
      user = linked
    } else {
      return
    }
    guard user != remembered else { return }
    remembered = user
    if let user { defaults.set(user.rememberedFields, forKey: Self.rememberedKey) }
    else { defaults.removeObject(forKey: Self.rememberedKey) }
  }

  /// The signed-in user's id, which is also the owner of every row.
  var userId: String? {
    if case .signedIn(let user) = state { user.id } else { nil }
  }

  /// Signs the device out of its Alight Account, which signs out every
  /// Alight app on it.
  func signOut() async {
    await account.signOut()
    profile = await account.profile()
    linked = nil
    loaded = true
    remember()
  }

  /// A token for the current Harmony user, for account settings.
  func token() async throws(SessionError) -> String {
    guard case .signedIn(let user) = state else { throw .signedOut }
    return try await token(for: user)
  }

  /// A sync connection never authenticates as an account selected later.
  func token(for user: HarmonyUser) async throws(SessionError) -> String {
    guard let profile, user.belongs(to: profile),
          case .signedIn(let active) = state, active.id == user.id else { throw .signedOut }
    return try await account.accessToken(forSubject: profile.subject)
  }
}

/// One link to ask the server for: which account, on which server.
struct LinkRequest: Hashable {
  let subject: String
  let base: URL
}

/// Why ``SessionManager/token()`` has no token.
enum SessionError: Error, Equatable {
  case signedOut
  /// The account could not give a token, saying why.
  case account(String)
}
