import Foundation
import HarmonyAuth
import Logging
import Testing

@Suite("Linking Alight Accounts to Harmony accounts")
struct AlightAccountSignInTests {
  static var issuer: String { AlightAccountTokenVerifierTests.pool.issuer.absoluteString }

  @Test("a person with no link gets a new account, once; later sign-ins read the link")
  func newAccount() async throws {
    let rig = try Rig()
    #expect(try await rig.signIn() == "account_new")
    #expect(await rig.store.links.values.first?.kind == .new)
    #expect(try await rig.signIn() == "account_new")
    #expect(await rig.store.saves == 1)
  }

  @Test("an operator link to a Clerk-era account is the account the person signs in as")
  func operatorLink() async throws {
    let rig = try Rig()
    await rig.store.preload(
      AlightAccountLink(issuer: Self.issuer, subject: "8a1b-subject", owner: "user_3Jlmy", kind: .operatorLink, created: 0))
    #expect(try await rig.signIn() == "user_3Jlmy")
    #expect(await rig.store.saves == 0)
  }

  @Test("switching between subjects with a shared email preserves each account's owner")
  func personalAndWorkAccounts() async throws {
    let rig = try Rig(newOwner: AlightAccountSignIn.makeOwner)
    var personal = AlightAccountTokenVerifierTests.claims()
    personal["email"] = "shared@example.invalid"
    var work = personal
    work["sub"] = "work-subject"
    let personalOwner = try await rig.signIn(claims: personal)
    let workOwner = try await rig.signIn(claims: work)
    #expect(personalOwner != workOwner)
    #expect(try await rig.signIn(claims: personal) == personalOwner)
    #expect(try await rig.signIn(claims: work) == workOwner)
    #expect(try await rig.linker.existingOwner(ofSubject: "work-subject") == workOwner)
  }

  @Test("the first link of a subject holds over a racing one")
  func firstLinkWins() async throws {
    let rig = try Rig()
    await rig.store.preload(
      AlightAccountLink(issuer: Self.issuer, subject: "8a1b-subject", owner: "account_first", kind: .new, created: 0),
      hiddenFromReads: true)
    #expect(try await rig.signIn() == "account_first")
  }

  @Test("before the links are attached, sign-in is refused as starting")
  func starting() async throws {
    let rig = try Rig()
    await #expect(throws: AlightAccountSignInError.starting) {
      try await rig.linker.owner(for: rig.signer.token(AlightAccountTokenVerifierTests.claims()))
    }
  }

  @Test("with new accounts off, an unlinked person is refused and nothing is written; a linked one signs in")
  func newAccountsOff() async throws {
    let rig = try Rig(createsAccounts: false)
    await #expect(throws: AlightAccountSignInError.unlinked) { try await rig.signIn() }
    #expect(await rig.store.links.isEmpty)
    await rig.store.preload(
      AlightAccountLink(issuer: Self.issuer, subject: "8a1b-subject", owner: "user_3Jlmy", kind: .operatorLink, created: 0))
    #expect(try await rig.signIn() == "user_3Jlmy")
  }

  @Test("a refused token never reaches the links")
  func refusedToken() async throws {
    let rig = try Rig()
    await #expect(throws: AlightAccountSignInError.token(.wrongClient)) {
      try await rig.signIn(claims: AlightAccountTokenVerifierTests.claims().merging(["client_id": "other"]) { $1 })
    }
    #expect(await rig.store.links.isEmpty)
  }

  @Test("operator links reject malformed pairs and either kind of ambiguous account mapping")
  func operatorLinksParse() {
    let links = AlightAccountOperatorLinks(" 8a1b-c2=user_3Jlmy , 9c=account_x")
    #expect(links?.links.map(\.subject) == ["8a1b-c2", "9c"])
    #expect(links?.links.map(\.owner) == ["user_3Jlmy", "account_x"])
    #expect(AlightAccountOperatorLinks("") == nil)
    #expect(AlightAccountOperatorLinks("sub-only") == nil)
    #expect(AlightAccountOperatorLinks("=personal=account_a") == nil)
    #expect(AlightAccountOperatorLinks("a=b,a=c") == nil)
    #expect(AlightAccountOperatorLinks("personal=account_a,work= account_a ") == nil)
    #expect(AlightAccountOperatorLinks("a=b/../c") == nil)
  }

  @Test("operator link validation detects an owner collision at the end of a large directory")
  func largeDirectory() throws {
    let directory = (0..<10_000).map { "subject_\($0)=account_\($0)" }.joined(separator: ",")
    let collision = directory + ",work=account_0"
    let clock = ContinuousClock()
    let start = clock.now
    let parsed = try #require(AlightAccountOperatorLinks(directory))
    let ambiguous = AlightAccountOperatorLinks(collision)
    print("Validated two operator directories of \(parsed.links.count) links in \(start.duration(to: clock.now))")
    #expect(ambiguous == nil)
  }
}

/// A sign-in over in-memory links.
private struct Rig {
  let signer: AccessTokenSigner
  let linker: AlightAccountSignIn
  let store = MemoryLinkStore()

  init(createsAccounts: Bool = true, newOwner: @escaping @Sendable () -> String = { "account_new" }) throws {
    signer = try AccessTokenSigner()
    linker = AlightAccountSignIn(
      verifier: signer.verifier(), logger: Logger(label: "test"), createsAccounts: { createsAccounts },
      now: { AlightAccountTokenVerifierTests.now }, newOwner: newOwner)
  }

  func signIn(claims: [String: any Sendable] = AlightAccountTokenVerifierTests.claims()) async throws -> String {
    await linker.attach(store)
    return try await linker.owner(for: signer.token(claims))
  }
}

private actor MemoryLinkStore: AlightAccountLinkStore {
  private(set) var links: [String: AlightAccountLink] = [:]
  private(set) var saves = 0
  private var hidden: Set<String> = []

  /// Stores `link`; a hidden one is missed by reads, as a link another
  /// sign-in writes between this one's read and its write.
  func preload(_ link: AlightAccountLink, hiddenFromReads: Bool = false) {
    links[link.subject] = link
    if hiddenFromReads { hidden.insert(link.subject) }
  }

  func link(issuer: String, subject: String) async throws -> AlightAccountLink? {
    hidden.contains(subject) ? nil : links[subject]
  }

  func save(_ link: AlightAccountLink) async throws -> AlightAccountLink {
    saves += 1
    if let existing = links[link.subject] { return existing }
    links[link.subject] = link
    return link
  }
}
