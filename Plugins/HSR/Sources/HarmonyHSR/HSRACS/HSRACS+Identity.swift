// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// The outcome of creating a Cairn repository through ACS.
public struct HSRACSCairnCreation: Codable, Sendable, Equatable {
  /// The repository and organization requested, even when recording ownership failed.
  public struct Repository: Codable, Sendable, Equatable {
    public let name: String
    public let organization: String
    public let arn: String
  }

  public let repository: Repository
  /// Only true after ACS records the owner.
  public let owned: Bool
  /// Recovery advice when the owner could not be recorded.
  public let warning: String?
}

/// IAM and the audit trail. Identity is global: every region answers the same.
extension HSRACS {
  /// Creates a repository. If ownership was not recorded, retry the same
  /// call as the original creator after checking the returned warning.
  public static func createCairnRepository(
    organization: String, name: String, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSCairnCreation {
    try call("repositories.create", HSRACSRequest(region: region, id: organization, name: name), on: machine)
  }

  /// Deletes an organization-owned repository and returns its name.
  /// Cairn refuses deletion while changesets are active.
  public static func deleteCairnRepository(
    organization: String, name: String, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSDeleted {
    try call("repositories.delete", HSRACSRequest(region: region, id: organization, name: name), on: machine)
  }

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
  /// `putSecret`, never show it.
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

  /// The filters of `audit`, set in any order:
  /// `HSRACS.Audit().principal("ci").limit(20)`.
  public struct Audit: HSRRequest, Equatable {
    /// At most this many events.
    public var limit: Int = 50
    /// Events to skip, the newest first.
    public var offset: Int = 0
    /// Only this principal's events.
    public var principal: String?
    /// Only this action's events, such as `compute:RunInstances`.
    public var action: String?
    /// The region; the computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// The audit trail, newest first, as the filter selects:
  /// `audit(HSRACS.Audit().action("compute:RunInstances").limit(20))`.
  public static func audit(_ filter: Audit = Audit(), on machine: String? = nil) throws -> [HSRACSAuditEvent] {
    try call(
      "audit",
      HSRACSRequest(
        region: filter.region, limit: filter.limit, offset: filter.offset, principal: filter.principal,
        action: filter.action),
      on: machine)
  }
}
