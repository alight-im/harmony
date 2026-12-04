// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Managed databases, queues and secrets.
extension HSRACS {
  /// The region's managed KwiftDB clusters, optionally only one project's.
  public static func databases(
    project: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> [HSRACSDatabase] {
    try call("databases.list", HSRACSRequest(region: region, project: project), on: machine)
  }

  /// One managed KwiftDB cluster: its endpoint and state.
  public static func database(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSDatabase {
    try call("databases.get", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// Selects one page of queues on a regional control plane.
  public struct Queues: HSRRequest, Equatable {
    /// Position to resume from, as returned by the previous page.
    public var offset: Int = 0
    /// Maximum number of queues to return.
    public var limit: Int = 20
    /// The region, or the host's default control plane when omitted.
    public var region: String?

    public init() {}
  }

  /// Lists message queues. Continue with `queues(HSRACS.Queues().offset(next))`
  /// when the response has a next offset.
  public static func queues(_ page: Queues = Queues(), on machine: String? = nil) throws -> HSRACSQueuePage {
    try call(
      "queues.list",
      HSRACSRequest(region: page.region, limit: page.limit, offset: page.offset), on: machine)
  }

  /// The region's secrets, without their values, optionally only one project's.
  public static func secrets(project: String? = nil, region: String? = nil, on machine: String? = nil) throws -> [HSRACSSecret] {
    try call("secrets.list", HSRACSRequest(region: region, project: project), on: machine)
  }

  /// Stores `value` as the secret `name`: a new version when the project
  /// already has a secret of that name, else a new secret. The host sends
  /// the value in the request body and returns the secret metadata.
  public static func putSecret(
    name: String, value: String, project: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSSecret {
    try call("secrets.put", HSRACSRequest(region: region, project: project, name: name, value: value), on: machine)
  }

  /// A secret's newest value, in clear. Only call it when the person asked
  /// for the value; never show it otherwise.
  public static func revealSecret(_ id: String, region: String? = nil, on machine: String? = nil) throws -> String {
    try call("secrets.reveal", HSRACSRequest(region: region, id: id), on: machine)
  }
}
