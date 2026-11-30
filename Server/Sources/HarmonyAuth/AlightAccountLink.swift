/// An Alight Account's link to the Harmony account it signs in as.
public struct AlightAccountLink: Sendable, Equatable {
  /// The pool's issuer and the person's subject there.
  public var issuer: String
  public var subject: String
  /// The Harmony account.
  public var owner: String
  public var kind: Kind
  /// When the link was made, in milliseconds since 1970.
  public var created: Int64

  /// How the owner was chosen.
  public enum Kind: String, Sendable, Equatable {
    /// A new account, made at the person's first sign-in.
    case new
    /// An existing account the operator named (`HARMONY_ACCOUNT_LINKS`),
    /// such as one made while apps signed in with Clerk.
    case operatorLink = "operator"
  }

  public init(issuer: String, subject: String, owner: String, kind: Kind, created: Int64) {
    self.issuer = issuer
    self.subject = subject
    self.owner = owner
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

/// Where the Alight programs each account's last token carried are kept
/// (`account_programs`, docs/DATA.md, Sign-in).
public protocol AlightAccountProgramsStore: Sendable {
  /// Records that `owner`'s token carried `programs` at `at` (ms).
  func save(programs: [String], of owner: String, at: Int64) async throws
}
