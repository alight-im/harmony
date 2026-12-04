import Foundation
import Logging

/// Signs apps in with Alight Account access tokens, and finds the Harmony
/// account each person signs in as (docs/DATA.md, Sign-in).
///
/// A person's Alight Account is linked once and for good: to the account the
/// operator named for it (`HARMONY_ACCOUNT_LINKS`, written at start before
/// they sign in), or, at their first sign-in without one, to a new account
/// `account_<32 hex>`. The first link written for a subject holds, so racing
/// first sign-ins agree on one account.
public actor AlightAccountSignIn {
  public nonisolated let verifier: AlightAccountTokenVerifier
  private let logger: Logger
  private let now: @Sendable () -> Date
  private let newOwner: @Sendable () -> String
  /// Whether a person with no link gets a new account; when not, their
  /// sign-in is refused and their subject logged, for the operator to link.
  private let createsAccounts: @Sendable () -> Bool
  /// Set once the database can be written; sign-ins before that are refused.
  private var store: (any AlightAccountLinkStore)?
  /// Subjects already linked, so a known person signs in without a read.
  private var owners: [String: String] = [:]
  /// Where programs are recorded, once the database can be written.
  private var programsStore: (any AlightAccountProgramsStore)?
  /// The programs last recorded per account, so an unchanged token writes nothing.
  private var recordedPrograms: [String: [String]] = [:]

  /// - Parameters:
  ///   - createsAccounts: Whether a person with no link gets a new account,
  ///     asked at each such sign-in.
  ///   - newOwner: Makes a new account's id.
  public init(
    verifier: AlightAccountTokenVerifier,
    logger: Logger,
    createsAccounts: @escaping @Sendable () -> Bool = { true },
    now: @escaping @Sendable () -> Date = Date.init,
    newOwner: @escaping @Sendable () -> String = AlightAccountSignIn.makeOwner
  ) {
    self.verifier = verifier
    self.createsAccounts = createsAccounts
    self.logger = logger
    self.now = now
    self.newOwner = newOwner
  }

  /// Starts signing in, keeping links in `store`.
  public func attach(_ store: any AlightAccountLinkStore) {
    self.store = store
  }

  /// Starts recording programs in `store`.
  public func attach(programs store: any AlightAccountProgramsStore) {
    programsStore = store
  }

  /// The Harmony account `token` signs in as, linking its person to a new
  /// account first when they have no link.
  public func owner(for token: String) async throws(AlightAccountSignInError) -> String {
    try await signIn(token).owner
  }

  /// The Harmony account `token` signs in as and the Alight programs it
  /// carries, linking its person to a new account first when they have none.
  public func signIn(_ token: String) async throws(AlightAccountSignInError) -> (owner: String, programs: [String]) {
    let identity: AlightAccountIdentity
    do { identity = try await verifier.identity(for: token) } catch { throw .token(error) }
    let owner = try await owner(ofSubject: identity.subject)
    if recordedPrograms[owner] != identity.programs, let programsStore {
      do {
        try await programsStore.save(programs: identity.programs, of: owner, at: Int64((now().timeIntervalSince1970 * 1_000).rounded()))
        recordedPrograms[owner] = identity.programs
      } catch {
        logger.error("alight programs were not recorded", metadata: ["account": "\(owner)", "error": "\(error)"])
        throw .unavailable("programs write failed: \(error)")
      }
    }
    return (owner, identity.programs)
  }

  /// The account a subject is already linked to, or nil: never makes one.
  /// Hook sessions (docs/HOOKS.md) sign in this way.
  public func existingOwner(ofSubject subject: String) async throws(AlightAccountSignInError) -> String? {
    if let owner = owners[subject] { return owner }
    guard let store else { throw .starting }
    do {
      let owner = try await store.link(issuer: verifier.pool.issuer.absoluteString, subject: subject)?.owner
      if let owner { owners[subject] = owner }
      return owner
    } catch {
      throw .unavailable("link read failed: \(error)")
    }
  }

  private func owner(ofSubject subject: String) async throws(AlightAccountSignInError) -> String {
    if let owner = owners[subject] { return owner }
    guard let store else { throw .starting }
    let issuer = verifier.pool.issuer.absoluteString
    do {
      if let link = try await store.link(issuer: issuer, subject: subject) {
        owners[subject] = link.owner
        return link.owner
      }
    } catch {
      logger.error("alight account link read failed", metadata: ["subject": "\(subject)", "error": "\(error)"])
      throw .unavailable("link read failed: \(error)")
    }
    guard createsAccounts() else {
      logger.notice("alight account sign-in refused: not linked and new accounts are off", metadata: ["subject": "\(subject)"])
      throw .unlinked
    }
    let created = Int64((now().timeIntervalSince1970 * 1_000).rounded())
    let proposed = AlightAccountLink(issuer: issuer, subject: subject, owner: newOwner(), kind: .new, created: created)
    let link: AlightAccountLink
    do { link = try await store.save(proposed) } catch {
      logger.error("alight account link write failed", metadata: ["subject": "\(subject)", "error": "\(error)"])
      throw .unavailable("link write failed: \(error)")
    }
    logger.notice(
      "alight account linked", metadata: ["subject": "\(subject)", "account": "\(link.owner)", "linked": "\(link.kind.rawValue)"])
    owners[subject] = link.owner
    return link.owner
  }

  /// A new account's id: `account_` and 32 lowercase hex digits, which every
  /// key, file path and tunnel token can hold.
  public static func makeOwner() -> String {
    "account_" + UUID().uuidString.lowercased().replacing("-", with: "")
  }
}
