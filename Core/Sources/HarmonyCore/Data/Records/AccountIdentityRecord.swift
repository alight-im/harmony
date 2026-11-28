/// One row of the `account_identities` table: a sign-in identity from an
/// outside account system and the Harmony account (`owner`) it signs in as.
///
/// Server-only: no query reads it. The owner is Harmony's own stable account
/// id. Accounts made while apps signed in with Clerk keep their Clerk user id
/// as that id, so none of their rows move; the operator links an Alight
/// Account to one of them (docs/DATA.md, Sign-in).
public struct AccountIdentityRecord: Codable, Sendable, Equatable {
  /// The account system's token issuer, such as the Alight Account user
  /// pool's `https://cognito-idp.<region>.amazonaws.com/<pool>`.
  public var issuer: String
  /// The person's immutable subject (`sub`) at that issuer.
  public var subject: String
  /// The Harmony account the identity signs in as.
  public var owner: String
  /// How the owner was chosen.
  public var linked: AccountIdentityLinkKind
  /// When the row was written, in milliseconds since 1970.
  public var created: Int64

  public init(issuer: String, subject: String, owner: String, linked: AccountIdentityLinkKind, created: Int64) {
    self.issuer = issuer
    self.subject = subject
    self.owner = owner
    self.linked = linked
    self.created = created
  }
}

/// How an identity's Harmony account was chosen.
public enum AccountIdentityLinkKind: String, Codable, Sendable, Equatable {
  /// A new account, made at the person's first sign-in.
  case new
  /// An existing account the operator named (`HARMONY_ACCOUNT_LINKS`).
  case operatorLink = "operator"
}
