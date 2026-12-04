/// `harmony-hook-review`'s arguments (docs/HOOKS.md, The review hook).
public struct HookReviewRequest: Codable, Sendable, Equatable {
  /// The caller's idempotency key, at most 200 characters, such as
  /// `cairn:tessera:1457:3`.
  public var hook: String
  /// The new review's id (lowercase UUID text); a repeated `hook` answers
  /// the first call's review instead.
  public var review: String
  public var system: String
  public var repository: String
  public var change: String
  public var revision: String
  public var callback: HookCallback
  public var at: Int64
  /// The model that wrote the change, as the caller recorded it from the
  /// push; nil when a person wrote it or nothing was recorded.
  public var writer: String?
  /// The changed paths that make the change security-sensitive, by the
  /// caller's own rules; nil or empty when none does.
  public var sensitive: [String]?
  /// The person's choice for the caller's `avoidAuthor` option; nil is on.
  public var avoidWriter: Bool?

  public init(
    hook: String, review: String, system: String, repository: String, change: String, revision: String, callback: HookCallback,
    at: Int64, writer: String? = nil, sensitive: [String]? = nil, avoidWriter: Bool? = nil
  ) {
    self.writer = writer
    self.sensitive = sensitive
    self.avoidWriter = avoidWriter
    self.hook = hook
    self.review = review
    self.system = system
    self.repository = repository
    self.change = change
    self.revision = revision
    self.callback = callback
    self.at = at
  }

  public var reference: ChangeReference { ChangeReference(system: system, repository: repository, change: change) }
}

/// Where a hook review's results go: the caller's endpoint for this
/// revision and the capability it minted for it. Server-only: no query
/// answers it.
public struct HookCallback: Codable, Sendable, Equatable {
  /// Results are POSTed here; the snapshot is read from `url` with
  /// `/review-snapshot` in place of `/harmony-review`.
  public var url: String
  public var capability: String

  public init(url: String, capability: String) {
    self.url = url
    self.capability = capability
  }
}

/// What `harmony-hook-review` answers.
public struct HookReceipt: Codable, Sendable, Equatable {
  public var hook: String
  public var review: String
  public var state: CodeReviewRecord.State
  /// Whether this `hook` was seen before (nothing changed).
  public var duplicate: Bool

  public init(hook: String, review: String, state: CodeReviewRecord.State, duplicate: Bool) {
    self.hook = hook
    self.review = review
    self.state = state
    self.duplicate = duplicate
  }
}

/// Who asked for a hook review: on `code_reviews.origin`.
public struct HookOrigin: Codable, Sendable, Equatable {
  /// The `hook_requests` row (same owner) that holds the callback.
  public var hook: String
  /// The calling service (`cairn`).
  public var actor: String
  public var subject: String
  public var organization: String?
  public var seat: String?
  /// The model that wrote the change, when the caller said.
  public var writer: String?
  /// The paths that make the change security-sensitive, when any does.
  public var sensitive: [String]?

  public init(hook: String, actor: String, subject: String, organization: String?, seat: String?, writer: String? = nil, sensitive: [String]? = nil) {
    self.writer = writer
    self.sensitive = sensitive
    self.hook = hook
    self.actor = actor
    self.subject = subject
    self.organization = organization
    self.seat = seat
  }
}

/// A hook session's identity: what the delegation token it signed in with
/// grants (docs/HOOKS.md, Transport). It is a document, never text, so every
/// function that needs a signed-in account (`Caller.owner`) refuses it.
public struct HookGrant: Codable, Sendable, Equatable {
  /// The Harmony account the token's subject is linked to.
  public var owner: String
  public var actor: String
  public var subject: String
  public var organization: String?
  public var seat: String?
  public var scopes: [String]
  /// `arn:alight:<service>:<organization>:<resource>`.
  public var resource: String
  /// The callback origins registered for `actor` (`HARMONY_HOOK_CALLERS`).
  public var callbackOrigins: [String]
  /// The delegation token's id, for the log.
  public var token: String

  public init(
    owner: String, actor: String, subject: String, organization: String?, seat: String?, scopes: [String], resource: String,
    callbackOrigins: [String], token: String
  ) {
    self.owner = owner
    self.actor = actor
    self.subject = subject
    self.organization = organization
    self.seat = seat
    self.scopes = scopes
    self.resource = resource
    self.callbackOrigins = callbackOrigins
    self.token = token
  }

  /// The scope ACS issues to Cairn for one repository review.
  public static let reviewScope = "harmony:hooks.review"
  /// The settings and usage key for code reviews.
  public static let reviewFeature = "review"
}

/// One hook as `harmony-hooks` answers it: the row without its callback.
public struct HookSummary: Codable, Sendable, Equatable {
  public var hook: String
  public var actor: String
  public var kind: String
  public var review: String
  public var organization: String?
  public var seat: String?
  public var subject: String
  public var at: Int64

  public init(_ record: HookRequestRecord) {
    hook = record.hook
    actor = record.actor
    kind = record.kind
    review = record.review
    organization = record.organization
    seat = record.seat
    subject = record.subject
    at = record.at
  }
}
