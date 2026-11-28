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
  private let createsAccounts: Bool
  /// Set once the database can be written; sign-ins before that are refused.
  private var store: (any AlightAccountLinkStore)?
  /// Subjects already linked, so a known person signs in without a read.
  private var owners: [String: String] = [:]

  /// - Parameters:
  ///   - createsAccounts: Whether a person with no link gets a new account.
  ///   - newOwner: Makes a new account's id.
  public init(
    verifier: AlightAccountTokenVerifier,
    logger: Logger,
    createsAccounts: Bool = true,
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

  /// The Harmony account `token` signs in as, linking its person to a new
  /// account first when they have no link.
  public func owner(for token: String) async throws(AlightAccountSignInError) -> String {
    let subject: String
    do { subject = try await verifier.subject(for: token) } catch { throw .token(error) }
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
    guard createsAccounts else {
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
