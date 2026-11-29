// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// IAM and the audit trail. Identity is global: every region answers the same.
extension HSRACS {
  /// Every IAM user.
  public static func users(region: String? = nil, on machine: String? = nil) throws -> [HSRACSUser] {
    try call("iam.users", HSRACSRequest(region: region), on: machine)
  }

  /// Every API key, without tokens.
  public static func apiKeys(region: String? = nil, on machine: String? = nil) throws -> [HSRACSAPIKey] {
    try call("iam.keys", HSRACSRequest(region: region), on: machine)
  }

  /// Mints an API key acting as `principal`, expiring after `ttlSeconds`
  /// when given. The answer holds the token, shown this once: store it with
  /// `putSecret`, never print it.
  public static func createAPIKey(
    name: String, principal: String, ttlSeconds: Int? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSCreatedAPIKey {
    try call(
      "iam.createKey", HSRACSRequest(region: region, name: name, ttlSeconds: ttlSeconds, principal: principal),
      on: machine)
  }

  /// Every IAM policy with its statements.
  public static func policies(region: String? = nil, on machine: String? = nil) throws -> [HSRACSPolicy] {
    try call("iam.policies", HSRACSRequest(region: region), on: machine)
  }

  /// The audit trail, `limit` events from `offset`, optionally only one
  /// principal's or one action's (such as `compute:RunInstances`).
  public static func audit(
    limit: Int = 50, offset: Int = 0, principal: String? = nil, action: String? = nil, region: String? = nil,
    on machine: String? = nil
  ) throws -> [HSRACSAuditEvent] {
    try call(
      "audit", HSRACSRequest(region: region, limit: limit, offset: offset, principal: principal, action: action),
      on: machine)
  }
}
