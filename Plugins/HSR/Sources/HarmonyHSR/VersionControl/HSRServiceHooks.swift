/// The hooks other Alight services called for the account, for Work scripts
/// (docs/HOOKS.md, Control). Read only: services call hooks, scripts do not.
public struct HSRServiceHooks: Sendable {
  /// The account's newest 50 hooks, newest first.
  public func list() throws -> [HSRServiceHook] {
    try HSRRemoteCall.call(plugin: "HSR", operation: "serviceHooks.list", request: HSRNoArguments(), as: [HSRServiceHook].self)
  }

  /// One hook among the newest 50, by its key (`cairn:tessera:1457:3`).
  public func read(_ hook: String) throws -> HSRServiceHook {
    try HSRRemoteCall.call(plugin: "HSR", operation: "serviceHooks.read", request: HSRServiceHookID(hook: hook), as: HSRServiceHook.self)
  }
}

/// One hook: who called it, through which organization seat, and the review
/// it started (`HSR.reviews.read` follows that).
public struct HSRServiceHook: Codable, Sendable, Equatable {
  public var hook: String
  public var actor: String
  public var kind: String
  public var review: String
  public var organization: String?
  public var seat: String?
  /// Milliseconds since 1970.
  public var at: Int64

  public init(hook: String, actor: String, kind: String, review: String, organization: String?, seat: String?, at: Int64) {
    self.hook = hook
    self.actor = actor
    self.kind = kind
    self.review = review
    self.organization = organization
    self.seat = seat
    self.at = at
  }
}

/// A hook's key, in a call.
public struct HSRServiceHookID: Codable, Sendable {
  public var hook: String
  public init(hook: String) { self.hook = hook }
}

extension HSR {
  /// The hooks other Alight services called for the account (docs/HOOKS.md).
  public static var serviceHooks: HSRServiceHooks { HSRServiceHooks() }
}
