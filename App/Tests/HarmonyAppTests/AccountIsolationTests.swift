import AlightAccount
import Foundation
import Testing

@testable import HarmonyApp

@MainActor
struct AccountIsolationTests {
  private let base = URL(string: "https://harmony.example")!
  private let person = DeviceAccountProfile(subject: "same-person", email: "shared@example.test", name: nil)

  /// Two selections can have an identical profile while the server
  /// authenticates their access tokens as different Harmony owners.
  private final class Account: SessionAccount {
    var subject = "same-person"
    var token = UUID().uuidString
    var failure: SessionError?
    var activeProfile: DeviceAccountProfile?
    var signIn: String?

    func localBinding(for profile: DeviceAccountProfile) throws(SessionError) -> Data? {
      guard let signIn, activeProfile == profile else { return nil }
      return RememberedUser.binding(person: "person", profile: profile, secret: signIn)
    }

    func profile() async -> DeviceAccountProfile? { activeProfile }

    func changes() -> AsyncStream<DeviceAccountProfile?> {
      AsyncStream { $0.finish() }
    }

    func accessToken(forSubject expected: String) async throws(SessionError) -> String {
      if let failure { throw failure }
      guard expected == subject else { throw .signedOut }
      return token
    }

    func signOut() async { subject = "" }
  }

  @Test func aRejectedWorkGrantKeepsTheReplicaClosedAndOffersAnotherAccount() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    let work = DeviceAccountProfile(subject: "work", email: person.email, name: "Team", organization: "org")
    account.subject = work.subject
    let session = SessionManager(account: account, defaults: defaults) { _, _ in
      throw AccountOwnerLookupError.refused("malformed")
    }
    session.select(work)
    await session.link(try #require(session.linkRequest(base: base)))
    #expect(session.userId == nil)
    #expect(session.state == .linking(work))
    #expect(session.needsSignIn)
    session.select(person)
    #expect(session.linkFailure == nil)
  }

  @Test func renewalFailureClosesTheReplicaAndResumePicksUpAnUnannouncedSwitch() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    account.activeProfile = person
    let personalToken = account.token
    let session = SessionManager(account: account, defaults: defaults) { _, token in
      token == personalToken ? "personal" : "work"
    }
    session.select(person)
    await session.link(try #require(session.linkRequest(base: base)))
    guard case .signedIn(let old) = session.state else {
      Issue.record("Personal session could not open")
      return
    }
    account.failure = .account(.unavailable(.network))
    await session.resume()
    #expect(session.state == .linking(person))
    #expect(session.linkFailure != nil)
    account.failure = nil
    session.retryLink()
    await session.link(try #require(session.linkRequest(base: base)))
    #expect(session.userId == "personal")
    await #expect(throws: SessionError.signedOut) { _ = try await session.token(for: old) }

    let work = DeviceAccountProfile(subject: "other", email: nil, name: "Team", organization: "org")
    account.activeProfile = work
    account.subject = work.subject
    account.token = UUID().uuidString
    await session.resume()
    #expect(session.state == .linking(work))
    await session.link(try #require(session.linkRequest(base: base)))
    #expect(session.userId == "work")
  }

  @Test func offlineRestoreRequiresTheVerifiedCredentialAndServer() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    let personal = account.token
    var lookups = 0
    func open() -> SessionManager {
      SessionManager(account: account, defaults: defaults) { _, token in
        lookups += 1
        return token == personal ? "personal" : "work"
      }
    }
    let first = open()
    first.select(person)
    await first.link(try #require(first.linkRequest(base: base)))
    #expect(first.userId == "personal")
    let restored = open()
    #expect(restored.state == .restoring)
    restored.select(person)
    #expect(restored.state == .linking(person))
    await restored.link(try #require(restored.linkRequest(base: base)))
    #expect(restored.userId == "personal")
    #expect(lookups == 1)

    account.token = UUID().uuidString
    let switched = open()
    switched.select(person)
    #expect(switched.userId == nil)
    await switched.link(try #require(switched.linkRequest(base: base)))
    #expect(switched.userId == "work")
    let other = try #require(URL(string: "https://another.example"))
    #expect(switched.state(on: other) == .linking(person))
    await switched.link(try #require(switched.linkRequest(base: other)))
    #expect(lookups == 3)
  }

  @Test func offlineOpenIsBoundToTheVerifiedSignInAndSelection() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    account.activeProfile = person
    account.signIn = UUID().uuidString
    let initial = SessionManager(account: account, defaults: defaults) { _, _ in "personal" }
    initial.select(person)
    let request = try #require(initial.linkRequest(base: base))
    await initial.link(request)
    let binding = try #require(try account.localBinding(for: person))
    let cache = RememberedUser(defaults: defaults)
    let other = LinkRequest(subject: person.subject, base: URL(string: "https://other.example")!, selection: UUID())
    #expect(cache.owner(for: other, binding: binding) == nil)
    account.failure = .account(.unavailable(.network))
    let reopened = SessionManager(account: account, defaults: defaults) { _, _ in
      Issue.record("Opening a verified replica required the network")
      throw AccountOwnerLookupError.unavailable("offline")
    }
    reopened.select(person)
    await reopened.link(try #require(reopened.linkRequest(base: base)))
    await reopened.resume()
    #expect(reopened.userId == "personal")
    let work = DeviceAccountProfile(subject: person.subject, email: person.email, name: nil, organization: "org")
    account.activeProfile = work
    await reopened.resume()
    #expect(reopened.userId == nil)
    #expect(cache.owner(for: request, binding: try #require(try account.localBinding(for: work))) == nil)
    account.activeProfile = person
    account.signIn = UUID().uuidString
    #expect(cache.owner(for: request, binding: try #require(try account.localBinding(for: person))) == nil)
  }

  @Test func editingTheNamePreservesTheVerifiedReplicaAndOpenTransfers() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    account.activeProfile = person
    account.signIn = UUID().uuidString
    var checks = 0
    let session = SessionManager(account: account, defaults: defaults) { _, _ in
      checks += 1
      return "owner"
    }
    session.select(person)
    await session.link(try #require(session.linkRequest(base: base)))
    guard case .signedIn(let old) = session.state else { Issue.record("Expected an open account"); return }
    account.activeProfile = DeviceAccountProfile(subject: person.subject, email: person.email, name: "Sam")
    await session.resume()
    guard case .signedIn(let renamed) = session.state else { Issue.record("Rename closed the account"); return }
    #expect(renamed.request == old.request)
    #expect(renamed.displayName == account.activeProfile?.name)
    #expect(try await session.token(for: old) == account.token)
    #expect(checks == 1)
  }

  @Test func aLateOwnerLookupCannotReopenAPreviousSelection() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    var whileLinking: (() -> Void)?
    let session = SessionManager(account: account, defaults: defaults) { _, _ in
      whileLinking?()
      return "personal"
    }
    session.select(person)
    let initial = try #require(session.linkRequest(base: base))
    whileLinking = {
      session.select(nil)
      session.select(person)
    }
    await session.link(initial)
    whileLinking = nil
    #expect(session.state == .linking(person))
    let fingerprint = RememberedUser.fingerprint(account.token)
    #expect(RememberedUser(defaults: defaults).owner(for: initial, fingerprint: fingerprint) == nil)
    await session.link(try #require(session.linkRequest(base: base)))
    #expect(session.userId == "personal")
  }

  @Test func transfersAndSyncStayWithTheReplicaOwner() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    let workToken = UUID().uuidString
    let session = SessionManager(account: account, defaults: defaults) { _, token in
      token == workToken ? "work" : "personal"
    }
    session.select(person)
    await session.link(try #require(session.linkRequest(base: base)))
    guard case .signedIn(let previous) = session.state else {
      Issue.record("The original account could not sign in")
      return
    }
    account.token = UUID().uuidString
    #expect(try await session.token(for: previous) == account.token)
    account.token = workToken
    await #expect(throws: SessionError.signedOut) { try await session.token(for: previous) }
    #expect(session.userId == nil)
    await session.link(try #require(session.linkRequest(base: base)))
    #expect(session.userId == "work")
    await #expect(throws: SessionError.signedOut) { try await session.token(for: previous) }
    guard case .signedIn(let work) = session.state else {
      Issue.record("The work account could not sign in")
      return
    }
    account.subject = "different-person"
    await #expect(throws: SessionError.signedOut) { try await session.token(for: work) }
    #expect(session.userId == nil)
    await session.signOut()
    #expect(session.state == .signedOut)
  }

  @Test func renewalDuringLookupKeepsTheVerifiedSelectionAndRejectsTheStaleToken() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    account.activeProfile = person
    account.signIn = UUID().uuidString
    let rotating = UUID().uuidString
    let session = SessionManager(account: account, defaults: defaults) { _, token in
      if token == rotating { account.token = UUID().uuidString }
      return "owner"
    }
    session.select(person)
    await session.link(try #require(session.linkRequest(base: base)))
    guard case .signedIn(let user) = session.state else { Issue.record("Expected an open account"); return }
    account.token = rotating
    await #expect(throws: SessionError.account(.cancelled)) { try await session.token(for: user) }
    #expect(session.state == .signedIn(user))
    #expect(try await session.token(for: user) == account.token)
  }

  @Test func unverifiedReplacementTokenLocksThePreviousAccount() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    let first = account.token
    let offline = AccountOwnerLookupError.unavailable("offline")
    let session = SessionManager(account: account, defaults: defaults) { _, token in
      guard token == first else { throw offline }
      return "work"
    }
    session.select(person)
    await session.link(try #require(session.linkRequest(base: base)))
    guard case .signedIn(let work) = session.state else {
      Issue.record("The original account could not sign in")
      return
    }
    account.token = UUID().uuidString
    await #expect(throws: offline) { try await session.token(for: work) }
    #expect(session.state == .linking(person))
  }

  @Test func draftsArePrivateEvenWhenConversationKeysCoincide() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let personal = ComposerDrafts(owner: "personal", defaults: defaults)
    let work = ComposerDrafts(owner: "work", defaults: defaults)
    for key in ["new.chat.none", "new.work.none", UUID().uuidString] {
      personal.save("private", for: key)
      #expect(work.text(for: key).isEmpty)
      work.save("business", for: key)
      #expect(personal.text(for: key) == "private")
      personal.save("", for: key)
      #expect(work.text(for: key) == "business")
    }
  }

  @Test func locationChoicesAndHiddenPathsFollowTheirOwner() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let work = WorkLocations(owner: "work", defaults: defaults)
    work.device = "office"
    work.folder = "design"
    work.hiddenMachines = ["laptop"]
    work.hiddenFolders = ["payroll"]
    let personal = WorkLocations(owner: "personal", defaults: defaults)
    #expect(personal.device == nil && personal.folder == nil)
    #expect(personal.hiddenMachines.isEmpty && personal.hiddenFolders.isEmpty)
    personal.folder = "private"
    let reopened = WorkLocations(owner: "work", defaults: defaults)
    #expect(reopened.device == work.device && reopened.folder == work.folder)
    #expect(reopened.hiddenMachines == work.hiddenMachines && reopened.hiddenFolders == work.hiddenFolders)
  }

  @Test func repeatedTransfersReuseOneVerifiedAccount() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    var lookups = 0
    let session = SessionManager(account: account, defaults: defaults) { _, _ in
      lookups += 1
      return "work"
    }
    session.select(person)
    await session.link(try #require(session.linkRequest(base: base)))
    guard case .signedIn(let user) = session.state else {
      Issue.record("The work account could not sign in")
      return
    }
    let requests = 10_000
    let elapsed = try await ContinuousClock().measure {
      for _ in 0..<requests {
        _ = try await session.token(for: user)
      }
    }
    #expect(lookups == 1)
    print("Verified \(requests) transfer credentials in \(elapsed)")
  }

  @Test func unavailableOwnerKeepsSameLocalAccountUntilVerificationSucceeds() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let account = Account()
    account.activeProfile = person
    account.signIn = UUID().uuidString
    var online = true
    let session = SessionManager(account: account, defaults: defaults) { _, _ in
      guard online else { throw AccountOwnerLookupError.unavailable("offline") }
      return "owner"
    }
    session.select(person)
    await session.link(try #require(session.linkRequest(base: base)))
    guard case .signedIn(let user) = session.state else { Issue.record("Expected an open account"); return }
    account.token = UUID().uuidString
    online = false
    await #expect(throws: AccountOwnerLookupError.self) { _ = try await session.token(for: user) }
    #expect(session.state == .signedIn(user))
    #expect(session.linkRequest(base: base) == nil)
    online = true
    #expect(try await session.token(for: user) == account.token)
  }
}
