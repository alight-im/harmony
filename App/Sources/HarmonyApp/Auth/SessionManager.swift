import AlightAccount
import Foundation
import HarmonyClient
import Logging
import Observation

/// Follows the device's Alight Account. A selection must resolve to a
/// verified Harmony owner before its local files or replica can open.
@MainActor
@Observable
final class SessionManager {
  enum State: Equatable {
    case restoring
    case signedOut
    case linking(DeviceAccountProfile)
    case signedIn(HarmonyUser)
  }

  init(
    account: any SessionAccount = DeviceAccount.device, defaults: UserDefaults = .standard,
    lookup: @escaping @MainActor (URL, String) async throws -> String = {
      try await AccountOwnerLookup.owner(base: $0, token: $1)
    }
  ) {
    self.account = account
    self.remembered = RememberedUser(defaults: defaults)
    self.lookup = lookup
  }

  private let account: any SessionAccount
  private let remembered: RememberedUser
  private let lookup: @MainActor (URL, String) async throws -> String
  private static let logger = Logger(label: "harmony.session")

  private var loaded = false
  private var profile: DeviceAccountProfile?
  /// Distinguishes switching away and back, even for the same person.
  private var selection = UUID()
  private var linked: HarmonyUser?
  @ObservationIgnored private var verifiedFingerprint: Data?
  @ObservationIgnored private var verifiedBinding: Data?
  enum LinkFailure { case unavailable, rejected }
  private(set) var linkFailure: LinkFailure?
  var needsSignIn: Bool { linkFailure == .rejected }

  var state: State {
    guard loaded else { return .restoring }
    guard let profile else { return .signedOut }
    if let linked { return .signedIn(linked) }
    return .linking(profile)
  }

  /// A server change must hide the old replica before its replacement opens.
  func state(on base: URL) -> State {
    if let profile, let linked, linked.request.base != base { return .linking(profile) }
    return state
  }

  var userId: String? { linked?.id }

  func linkRequest(base: URL) -> LinkRequest? {
    guard let profile, linked?.request.base != base else { return nil }
    return LinkRequest(subject: profile.subject, base: base, selection: selection)
  }

  /// Observe every selection, including a different active account under
  /// the same person's profile. A late reply from the old selection cannot
  /// authorize the next one.
  func followAccount() async {
    for await profile in account.changes() {
      guard !Task.isCancelled else { return }
      observeSelection(profile)
    }
  }

  private func observeSelection(_ profile: DeviceAccountProfile?) {
    // Cross-app notifications also announce profile edits. Keep the open
    // replica only for the same verified sign-in and organization.
    if let profile, let linked, let verifiedBinding,
       profile.subject == linked.request.subject, profile.organization == linked.organization {
      do {
        if try account.localBinding(for: profile) == verifiedBinding {
          self.profile = profile
          self.linked = HarmonyUser(owner: linked.id, request: linked.request, profile: profile)
          return
        }
      } catch {
        Self.logger.notice("Could not verify the saved account selection", metadata: ["error": "\(error.localizedDescription)"])
      }
    }
    select(profile)
  }

  func select(_ profile: DeviceAccountProfile?) {
    selection = UUID()
    linked = nil
    verifiedFingerprint = nil
    verifiedBinding = nil
    linkFailure = nil
    self.profile = profile
    loaded = true
    if profile == nil { remembered.clear() }
  }

  /// Darwin notifications can be missed while the app is suspended. Never
  /// let an older read replace a selection made while it was in flight.
  func resume() async {
    let before = selection
    let current = await account.profile()
    guard !Task.isCancelled, before == selection else { return }
    if current != profile || linkFailure != nil {
      observeSelection(current)
    } else if let linked {
      do { _ = try await token(for: linked) }
      catch {
        Self.logger.notice("Could not resume the verified Harmony account", metadata: ["reason": "\(error.localizedDescription)"])
      }
    }
  }

  func retryLink() {
    select(profile)
  }

  private func recoverSelection(after request: LinkRequest) async {
    let current = await account.profile()
    guard selection == request.selection else { return }
    // A vanished or expired credential needs a fresh sign-in. A switch
    // in another app already supplied a different credential to verify.
    select(current?.subject == request.subject ? nil : current)
  }

  /// Links the current selection, retrying while the server is unreachable.
  func link(_ request: LinkRequest) async {
    while !Task.isCancelled, let profile, request == linkRequest(base: request.base) {
      var binding: Data?
      do {
        binding = try account.localBinding(for: profile)
        if let binding, let owner = remembered.owner(for: request, binding: binding) {
          // A verified local session opens immediately. The sync transport
          // still has to verify its own current token before sending anything.
          verifiedBinding = binding
          linked = HarmonyUser(owner: owner, request: request, profile: profile)
          linkFailure = nil
          return
        }
        let token = try await account.accessToken(forSubject: request.subject)
        guard !Task.isCancelled, request == linkRequest(base: request.base) else { return }
        let fingerprint = RememberedUser.fingerprint(token)
        let owner: String
        if let cached = remembered.owner(for: request, fingerprint: fingerprint) {
          owner = cached
        } else {
          owner = try await lookup(request.base, token)
          guard try await account.accessToken(forSubject: request.subject) == token else { continue }
        }
        guard !Task.isCancelled, request == linkRequest(base: request.base) else { return }
        let user = HarmonyUser(owner: owner, request: request, profile: profile)
        guard try account.localBinding(for: profile) == binding else { continue }
        remembered.save(user, fingerprint: fingerprint, binding: binding)
        verifiedBinding = binding
        verifiedFingerprint = fingerprint
        linked = user
        linkFailure = nil
        return
      } catch is CancellationError {
        Self.logger.debug("account link cancelled")
        return
      } catch {
        guard !Task.isCancelled, request == linkRequest(base: request.base) else { return }
        Self.logger.notice("account link failed", metadata: ["error": "\(error)"])
        if case SessionError.signedOut = error {
          remembered.revoke(request, binding: binding)
          await recoverSelection(after: request)
          return
        }
        recordFailure(error, request: request, binding: binding)
        if needsSignIn { return }
      }
      do { try await Task.sleep(for: HarmonyConnection.retryDelay) } catch {
        Self.logger.debug("account link stopped", metadata: ["reason": "\(error)"])
        return
      }
    }
  }

  private func recordFailure(_ error: any Error, request: LinkRequest, binding: Data?) {
    switch error {
    case AccountOwnerLookupError.refused, SessionError.account(.rejected), SessionError.account(.signedOut):
      remembered.revoke(request, binding: binding)
      linkFailure = .rejected
    default:
      Self.logger.debug("account link will be retried", metadata: ["error": "\(error.localizedDescription)"])
      linkFailure = .unavailable
    }
  }

  /// A network failure has no authority to unlock a different local account.
  private func keepLocal(_ user: HarmonyUser, after error: any Error) -> Bool {
    switch error {
    case AccountOwnerLookupError.unreachable, AccountOwnerLookupError.verifierUpdating,
         AccountOwnerLookupError.serverAnswered, SessionError.account(.unavailable),
         SessionError.account(.rateLimited), SessionError.account(.cancelled): break
    case SessionError.account(.sessionFailed(let status, _)) where status >= 500: break
    default: return false
    }
    guard let profile, let verifiedBinding, linked?.request == user.request && linked?.id == user.id else { return false }
    do {
      return try account.localBinding(for: profile) == verifiedBinding
        && remembered.owner(for: user.request, binding: verifiedBinding) == user.id
    } catch {
      Self.logger.notice("Could not verify local account selection", metadata: ["error": "\(error.localizedDescription)"])
      return false
    }
  }

  func signOut() async {
    if let linked { remembered.revoke(linked.request, binding: verifiedBinding) }
    select(nil)
    await account.signOut()
  }

  /// A connection and its transfers may use a refreshed credential only
  /// after the server confirms the same owner. Recheck the selection after
  /// suspension so an old connection cannot borrow the new account's token.
  func token(for user: HarmonyUser) async throws -> String {
    guard linked?.request == user.request && linked?.id == user.id else { throw SessionError.signedOut }
    let request = user.request
    let token: String
    do {
      token = try await account.accessToken(forSubject: request.subject)
    } catch {
      guard linked?.request == user.request && linked?.id == user.id else { throw SessionError.signedOut }
      switch error {
      case .signedOut:
        remembered.revoke(request, binding: verifiedBinding)
        await recoverSelection(after: request)
      case .account:
        if !keepLocal(user, after: error) {
          let binding = verifiedBinding
          select(profile)
          recordFailure(error, request: request, binding: binding)
        }
      }
      throw error
    }
    guard linked?.request == user.request && linked?.id == user.id else { throw SessionError.signedOut }
    let fingerprint = RememberedUser.fingerprint(token)
    if verifiedFingerprint != fingerprint {
      do {
        let owner = try await lookup(request.base, token)
        let current = try await account.accessToken(forSubject: request.subject)
        guard linked?.request == user.request && linked?.id == user.id, owner == user.id else {
          throw SessionError.signedOut
        }
        // A concurrent refresh supersedes this lookup. Never hand the caller
        // a stale token or revoke a still-verified local sign-in for a race.
        guard current == token else { throw SessionError.account(.cancelled) }
      } catch {
        // A different credential with no verified owner cannot leave the
        // previous account on screen while the linking task retries.
        if linked?.request == user.request && linked?.id == user.id, verifiedFingerprint != fingerprint, !keepLocal(user, after: error) {
          remembered.revoke(request, binding: verifiedBinding)
          select(profile)
        }
        throw error
      }
      guard let profile else { throw SessionError.signedOut }
      let binding = try account.localBinding(for: profile)
      remembered.save(user, fingerprint: fingerprint, binding: binding)
      verifiedBinding = binding
      verifiedFingerprint = fingerprint
    }
    return token
  }
}

/// One device selection on one Harmony server.
struct LinkRequest: Hashable {
  let subject: String
  let base: URL
  let selection: UUID
}

/// Why a device account could not return a token.
enum SessionError: LocalizedError, Equatable {
  case signedOut
  case account(AlightAccountError)

  var errorDescription: String? {
    switch self {
    case .signedOut, .account(.signedOut), .account(.rejected):
      "Your Alight session ended. Sign in again to continue."
    case .account(.unavailable):
      "Harmony couldn’t reach Alight Accounts to renew your sign-in."
    case .account(.keychain(let status)):
      "Harmony couldn’t read the saved sign-in. Unlock your device and try again (\(status))."
    case .account(.rateLimited):
      "Alight Accounts is limiting sign-in attempts. Try again in a moment."
    case .account(.sessionFailed(let status, _)):
      "Alight Accounts couldn’t renew this session (HTTP \(status))."
    case .account(.cancelled):
      "Sign-in was cancelled."
    case .account:
      "Alight Accounts couldn’t confirm this sign-in. Try again or choose another account."
    }
  }
}
