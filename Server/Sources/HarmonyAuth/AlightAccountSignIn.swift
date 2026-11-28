import Foundation
import Logging

/// Signs apps in with Alight Account access tokens, and finds the Harmony
/// account each person signs in as (docs/DATA.md, Sign-in).
///
/// The first time a person signs in, their Alight Account is linked once and
/// for good:
///
/// - to the account of the Clerk user who has the same **verified** email
///   address, so everyone who used Harmony through Clerk keeps their account
///   and every row of it — the account id stays the Clerk user id;
/// - or, when no Clerk user has it, to a new account `account_<32 hex>`.
///
/// It never links on an unverified address, never guesses between several
/// Clerk users, and refuses rather than starts a new account when Clerk
/// cannot be asked: a refused sign-in is retried, a forked account is not
/// undone.
public actor AlightAccountSignIn {
  public nonisolated let verifier: AlightAccountTokenVerifier
  private let emails: any AlightAccountEmailSource
  private let clerkUsers: (any ClerkUserDirectory)?
  private let logger: Logger
  private let now: @Sendable () -> Date
  private let newOwner: @Sendable () -> String
  /// Set once the database can be written; sign-ins before that are refused.
  private var store: (any AlightAccountLinkStore)?
  /// Subjects already linked, so a known person signs in without a read.
  private var owners: [String: String] = [:]

  /// - Parameters:
  ///   - clerkUsers: Where Clerk users are found by email; nil only once
  ///     Clerk accounts no longer need linking.
  ///   - newOwner: Makes a new account's id.
  public init(
    verifier: AlightAccountTokenVerifier,
    emails: any AlightAccountEmailSource,
    clerkUsers: (any ClerkUserDirectory)?,
    logger: Logger,
    now: @escaping @Sendable () -> Date = Date.init,
    newOwner: @escaping @Sendable () -> String = AlightAccountSignIn.makeOwner
  ) {
    self.verifier = verifier
    self.emails = emails
    self.clerkUsers = clerkUsers
    self.logger = logger
    self.now = now
    self.newOwner = newOwner
  }

  /// Starts signing in, keeping links in `store`.
  public func attach(_ store: any AlightAccountLinkStore) {
    self.store = store
  }

  /// The Harmony account `token` signs in as, linking its person first when
  /// they have never signed in with an Alight Account.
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
    let proposed = try await newLink(token: token, issuer: issuer, subject: subject)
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

  /// The link for a person's first sign-in.
  private func newLink(token: String, issuer: String, subject: String) async throws(AlightAccountSignInError) -> AlightAccountLink {
    let email: AlightAccountEmail
    do { email = try await emails.email(accessToken: token) } catch {
      logger.notice("alight account email unavailable", metadata: ["subject": "\(subject)", "error": "\(error)"])
      throw .email(error)
    }
    guard email.verified else { throw .unverifiedEmail }
    let created = Int64((now().timeIntervalSince1970 * 1_000).rounded())
    func link(_ owner: String, _ kind: AlightAccountLink.Kind) -> AlightAccountLink {
      AlightAccountLink(issuer: issuer, subject: subject, owner: owner, email: email.address, kind: kind, created: created)
    }
    guard let clerkUsers else { return link(newOwner(), .new) }
    let matches: [String]
    do { matches = try await clerkUsers.users(withVerifiedEmail: email.address) } catch {
      logger.error("clerk user lookup failed", metadata: ["subject": "\(subject)", "error": "\(error)"])
      throw .clerkUnavailable("\(error)")
    }
    switch matches.count {
    case 0: return link(newOwner(), .new)
    case 1: return link(matches[0], .clerkEmail)
    default:
      logger.error("several clerk users share a verified email", metadata: ["subject": "\(subject)", "clerk": "\(matches)"])
      throw .ambiguous
    }
  }

  /// A new account's id: `account_` and 32 lowercase hex digits, which every
  /// key, file path and tunnel token can hold.
  public static func makeOwner() -> String {
    "account_" + UUID().uuidString.lowercased().replacing("-", with: "")
  }
}
