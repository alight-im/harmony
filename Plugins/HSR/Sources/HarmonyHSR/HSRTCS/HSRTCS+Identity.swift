// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// IAM and the audit trail. Identity is global: every region answers the same.
extension HSRTCS {
  /// Every IAM user.
  public static func users(region: String? = nil, on machine: String? = nil) throws -> [HSRTCSUser] {
    try call("iam.users", HSRTCSRequest(region: region), on: machine)
  }

  /// Every API key, without tokens.
  public static func apiKeys(region: String? = nil, on machine: String? = nil) throws -> [HSRTCSAPIKey] {
    try call("iam.keys", HSRTCSRequest(region: region), on: machine)
  }

  /// Mints an API key acting as `principal`, expiring after `ttlSeconds`
  /// when given. The answer holds the token, shown this once: store it with
  /// `putSecret`, never print it.
  public static func createAPIKey(
    name: String, principal: String, ttlSeconds: Int? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> HSRTCSCreatedAPIKey {
    try call(
      "iam.createKey", HSRTCSRequest(region: region, name: name, ttlSeconds: ttlSeconds, principal: principal),
      on: machine)
  }

  /// Every IAM policy with its statements.
  public static func policies(region: String? = nil, on machine: String? = nil) throws -> [HSRTCSPolicy] {
    try call("iam.policies", HSRTCSRequest(region: region), on: machine)
  }

  /// The audit trail, `limit` events from `offset`, optionally only one
  /// principal's or one action's (such as `compute:RunInstances`).
  public static func audit(
    limit: Int = 50, offset: Int = 0, principal: String? = nil, action: String? = nil, region: String? = nil,
    on machine: String? = nil
  ) throws -> [HSRTCSAuditEvent] {
    try call(
      "audit", HSRTCSRequest(region: region, limit: limit, offset: offset, principal: principal, action: action),
      on: machine)
  }
}
