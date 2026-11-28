/// An Alight Account's link to the Harmony account it signs in as.
public struct AlightAccountLink: Sendable, Equatable {
  /// The pool's issuer and the person's subject there.
  public var issuer: String
  public var subject: String
  /// The Harmony account.
  public var owner: String
  /// The verified email address the link was made by.
  public var email: String
  public var kind: Kind
  /// When the link was made, in milliseconds since 1970.
  public var created: Int64

  /// How the owner was chosen.
  public enum Kind: String, Sendable, Equatable {
    /// The account of the Clerk user with the same verified email address.
    case clerkEmail = "clerk-email"
    /// A new account: no Clerk user had the address.
    case new
  }

  public init(issuer: String, subject: String, owner: String, email: String, kind: Kind, created: Int64) {
    self.issuer = issuer
    self.subject = subject
    self.owner = owner
    self.email = email
    self.kind = kind
    self.created = created
  }
}

/// Where links are kept: once written, a subject's link never changes.
public protocol AlightAccountLinkStore: Sendable {
  /// The link of `subject` at `issuer`, if it has one.
  func link(issuer: String, subject: String) async throws -> AlightAccountLink?
  /// Writes `link` unless its subject already has one, and answers the link
  /// that holds, so racing first sign-ins agree on one account.
  func save(_ link: AlightAccountLink) async throws -> AlightAccountLink
}
