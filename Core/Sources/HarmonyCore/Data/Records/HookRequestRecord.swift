/// One row of `hook_requests`: a hook another Alight service called for the
/// account (docs/HOOKS.md, Data). The first call with a `hook` key writes it;
/// a repeat reads it and changes nothing.
public struct HookRequestRecord: Codable, Sendable, Equatable {
  public var owner: String
  public var hook: String
  /// The calling service (`cairn`).
  public var actor: String
  /// `review`.
  public var kind: String
  /// The `code_reviews` row it started.
  public var review: String
  public var organization: String?
  public var seat: String?
  public var subject: String
  /// Server-only: where results go. `harmony-hooks` never answers it.
  public var callback: HookCallback
  public var at: Int64

  public init(owner: String, hook: String, actor: String, kind: String, review: String, organization: String?, seat: String?, subject: String, callback: HookCallback, at: Int64) {
    self.owner = owner
    self.hook = hook
    self.actor = actor
    self.kind = kind
    self.review = review
    self.organization = organization
    self.seat = seat
    self.subject = subject
    self.callback = callback
    self.at = at
  }
}

/// One row of `account_programs`: the Alight programs the account's last
/// verified access token carried (docs/DATA.md, Sign-in). Server-only.
public struct AccountProgramsRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// Program ids, sorted: `internal-developer`, `public-tester`, …
  public var programs: [String]
  /// When a token last said so, in milliseconds since 1970.
  public var verified: Int64

  public init(owner: String, programs: [String], verified: Int64) {
    self.owner = owner
    self.programs = programs
    self.verified = verified
  }

  /// The program that unlocks the Devin subscription.
  public static let internalDeveloper = "internal-developer"

  public var isInternalDeveloper: Bool { programs.contains(Self.internalDeveloper) }
}
