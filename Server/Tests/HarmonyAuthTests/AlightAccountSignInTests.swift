import Foundation
import HarmonyAuth
import Logging
import Testing

@Suite("Linking Alight Accounts to Harmony accounts")
struct AlightAccountSignInTests {
  @Test("a person with a Clerk account keeps it: linked by verified email, once")
  func linksToTheClerkAccount() async throws {
    let rig = try Rig(email: AlightAccountEmail(address: "Ada@Example.com", verified: true), clerk: .users(["user_3Jlmy"]))
    #expect(try await rig.signIn() == "user_3Jlmy")
    let link = try #require(await rig.store.links.values.first)
    #expect(link.kind == .clerkEmail)
    #expect(link.email == "Ada@Example.com")
    // Later sign-ins read the link and never ask Clerk or the pool again.
    #expect(try await rig.signIn() == "user_3Jlmy")
    #expect(await rig.clerk.asked == 1)
    #expect(await rig.emails.asked == 1)
  }

  @Test("a person without a Clerk account gets a new account")
  func newAccount() async throws {
    let rig = try Rig(email: AlightAccountEmail(address: "new@example.com", verified: true), clerk: .users([]))
    #expect(try await rig.signIn() == "account_new")
    #expect(await rig.store.links.values.first?.kind == .new)
  }

  @Test("an unverified email links nothing")
  func unverified() async throws {
    let rig = try Rig(email: AlightAccountEmail(address: "ada@example.com", verified: false), clerk: .users(["user_3Jlmy"]))
    await #expect(throws: AlightAccountSignInError.unverifiedEmail) { try await rig.signIn() }
    #expect(await rig.store.links.isEmpty)
    #expect(await rig.clerk.asked == 0)
  }

  @Test("several Clerk users with the address, or Clerk not answering, refuse instead of forking")
  func refusesRatherThanForks() async throws {
    let ambiguous = try Rig(email: AlightAccountEmail(address: "ada@example.com", verified: true), clerk: .users(["user_a", "user_b"]))
    await #expect(throws: AlightAccountSignInError.ambiguous) { try await ambiguous.signIn() }
    #expect(await ambiguous.store.links.isEmpty)
    let down = try Rig(email: AlightAccountEmail(address: "ada@example.com", verified: true), clerk: .down)
    await #expect(throws: AlightAccountSignInError.clerkUnavailable("unavailable(\"down\")")) { try await down.signIn() }
    #expect(await down.store.links.isEmpty)
  }

  @Test("the first link of a subject holds over a racing one")
  func firstLinkWins() async throws {
    let rig = try Rig(email: AlightAccountEmail(address: "new@example.com", verified: true), clerk: .users([]))
    await rig.store.preload(AlightAccountLink(
      issuer: AlightAccountTokenVerifierTests.pool.issuer.absoluteString, subject: "8a1b-subject", owner: "account_first",
      email: "new@example.com", kind: .new, created: 0), hiddenFromReads: true)
    #expect(try await rig.signIn() == "account_first")
  }

  @Test("a refused token never reaches the links")
  func refusedToken() async throws {
    let rig = try Rig(email: AlightAccountEmail(address: "ada@example.com", verified: true), clerk: .users([]))
    await #expect(throws: AlightAccountSignInError.token(.wrongClient)) {
      try await rig.signIn(claims: AlightAccountTokenVerifierTests.claims().merging(["client_id": "other"]) { $1 })
    }
    #expect(await rig.emails.asked == 0)
  }
}

/// A sign-in over in-memory links, a fixed email and a scripted Clerk.
private struct Rig {
  let signer: AccessTokenSigner
  let linker: AlightAccountSignIn
  let store = MemoryLinkStore()
  let emails: FixedEmail
  let clerk: ScriptedClerk

  init(email: AlightAccountEmail, clerk answer: ScriptedClerk.Answer) throws {
    signer = try AccessTokenSigner()
    emails = FixedEmail(email: email)
    clerk = ScriptedClerk(answer: answer)
    linker = AlightAccountSignIn(
      verifier: signer.verifier(), emails: emails, clerkUsers: clerk, logger: Logger(label: "test"),
      now: { AlightAccountTokenVerifierTests.now }, newOwner: { "account_new" })
  }

  func signIn(claims: [String: any Sendable] = AlightAccountTokenVerifierTests.claims()) async throws -> String {
    await linker.attach(store)
    return try await linker.owner(for: signer.token(claims))
  }
}

private actor MemoryLinkStore: AlightAccountLinkStore {
  private(set) var links: [String: AlightAccountLink] = [:]
  private var hidden: Set<String> = []

  /// Stores `link`; a hidden one is missed by reads, as a link another
  /// sign-in writes between this one's read and its write.
  func preload(_ link: AlightAccountLink, hiddenFromReads: Bool) {
    links[link.subject] = link
    if hiddenFromReads { hidden.insert(link.subject) }
  }

  func link(issuer: String, subject: String) async throws -> AlightAccountLink? {
    hidden.contains(subject) ? nil : links[subject]
  }

  func save(_ link: AlightAccountLink) async throws -> AlightAccountLink {
    if let existing = links[link.subject] { return existing }
    links[link.subject] = link
    return link
  }
}

private actor FixedEmail: AlightAccountEmailSource {
  let email: AlightAccountEmail
  private(set) var asked = 0

  init(email: AlightAccountEmail) {
    self.email = email
  }

  func email(accessToken: String) async throws(AlightAccountEmailError) -> AlightAccountEmail {
    asked += 1
    return email
  }
}

private actor ScriptedClerk: ClerkUserDirectory {
  enum Answer: Sendable {
    case users([String])
    case down
  }

  let answer: Answer
  private(set) var asked = 0

  init(answer: Answer) {
    self.answer = answer
  }

  func users(withVerifiedEmail email: String) async throws(ClerkUserDirectoryError) -> [String] {
    asked += 1
    switch answer {
    case .users(let ids): return ids
    case .down: throw .unavailable("down")
    }
  }
}
