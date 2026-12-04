import AlightAccount
import Foundation

/// What a Harmony session needs from the active device account.
@MainActor
protocol SessionAccount {
  func profile() async -> DeviceAccountProfile?
  func changes() -> AsyncStream<DeviceAccountProfile?>
  func accessToken(forSubject subject: String) async throws(SessionError) -> String
  func signOut() async
  func localBinding(for profile: DeviceAccountProfile) throws(SessionError) -> Data?
}

/// The device's Alight Account, the one account every Alight app shares
/// (like an Apple Account): someone signs in once, in any Alight app, and
/// Harmony is signed in as them too.
struct DeviceAccount: Sendable, SessionAccount {
  /// The account every Alight app on the device shares, or — when this build
  /// is not entitled to the shared Keychain group — Harmony's own.
  static let device: DeviceAccount = {
    let shared = AlightAccountConfiguration.development
    let group = AlightAccountKeychainGroup.usable()
    guard group != AlightAccountConfiguration.sharedKeychainAccessGroup else {
      let store = KeychainAlightAccountCredentialStore(accessGroup: group)
      return DeviceAccount(client: AlightAccountClient(configuration: shared, store: store), store: store)
    }
    // Harmony's own group: no other app wrote a legacy item there.
    let configuration = AlightAccountConfiguration(region: shared.region, clientID: shared.clientID, keychainAccessGroup: group)
    let store = KeychainAlightAccountCredentialStore(accessGroup: group, legacyAccessGroup: nil)
    return DeviceAccount(client: AlightAccountClient(configuration: configuration, store: store), store: store)
  }()

  /// The account client, for the sign-in form.
  let client: AlightAccountClient
  private let store: any AlightAccountCredentialStore

  /// Bind local access to the saved sign-in, even while the short-lived app
  /// token is being renewed. Never use a display name or email as authority.
  func localBinding(for profile: DeviceAccountProfile) throws(SessionError) -> Data? {
    do throws(AlightAccountError) {
      guard let credential = try store.load(), let secret = credential.tokens.refreshToken,
            !secret.isEmpty else { return nil }
      let person = credential.profile.subject
      let work = try store.linkedSelection(for: person)
      guard (work?.id ?? person) == profile.subject, work?.organization == profile.organization else { return nil }
      return RememberedUser.binding(person: person, profile: profile, secret: secret)
    } catch { throw .account(error) }
  }

  /// The signed-in person, or nil when the device has no account.
  func profile() async -> DeviceAccountProfile? {
    await client.profile.map(DeviceAccountProfile.init)
  }

  /// Every change to the device's account, starting with the current one:
  /// sign-in, sign-out and renames, in Harmony or any other Alight app.
  func changes() -> AsyncStream<DeviceAccountProfile?> {
    let changes = client.changes()
    return AsyncStream { continuation in
      let task = Task {
        for await profile in changes { continuation.yield(profile.map(DeviceAccountProfile.init)) }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// A current access token, refreshed when it is about to expire.
  ///
  /// - Throws: ``SessionError/signedOut`` when the device has no account or
  ///   its sign-in ended elsewhere; ``SessionError/account(_:)`` otherwise.
  func accessToken(forSubject subject: String) async throws(SessionError) -> String {
    do {
      return try await client.accessToken(forSubject: subject, application: .harmony)
    } catch .signedOut {
      throw .signedOut
    } catch {
      throw .account(error)
    }
  }

  /// Leaves the selected work account or ends the active personal sign-in.
  func signOut() async {
    await client.signOut()
  }
}

/// The signed-in person, as their Alight Account describes them.
struct DeviceAccountProfile: Sendable, Equatable {
  /// The account's immutable id.
  let subject: String
  let email: String?
  let name: String?

  let organization: String?

  init(subject: String, email: String?, name: String?, organization: String? = nil) {
    self.subject = subject
    self.email = email
    self.name = name
    self.organization = organization
  }

  fileprivate init(_ profile: AlightAccountProfile) {
    self.init(subject: profile.subject, email: profile.email, name: profile.name, organization: profile.organization)
  }

  /// What Harmony shows for the person.
  var displayName: String { name ?? email ?? "You" }
}
