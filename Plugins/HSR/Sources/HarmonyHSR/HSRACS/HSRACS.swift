// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Typed Alight Cloud Services operations, answered by the ACS App
/// (`acs`), whose HSR plugin runs the `acs` CLI on the computer. Every
/// region is its own control plane: each function takes `region:` (a name
/// from ``HSRACS/regions(on:)`` or a control plane URL; nil for the default
/// one), while identity (users, keys, policies) is the same in every region.
/// Each also takes an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls
/// on another machine). Credentials come from the computer: `ACS_ADDRESS`
/// and `ACS_TOKEN`, or `~/.acs/config.json`.
public enum HSRACS {
  /// The caller's identity on the control plane: who the credentials are.
  public static func whoami(region: String? = nil, on machine: String? = nil) throws -> HSRACSIdentity {
    try call("whoami", HSRACSRequest(region: region), on: machine)
  }

  /// Whether the control plane answers its health check, and the
  /// configuration it advertises.
  public static func status(region: String? = nil, on machine: String? = nil) throws -> HSRACSStatus {
    try call("status", HSRACSRequest(region: region), on: machine)
  }

  /// Every region and its control plane, from `GET v1/system/regions`: any
  /// control plane answers for all of them.
  public static func regions(on machine: String? = nil) throws -> [HSRACSRegion] {
    try call("regions", HSRACSRequest(), on: machine)
  }

  /// Any control-plane call, for what no typed function covers: `method`
  /// (`GET`, `POST`, `PUT`, `PATCH`, `DELETE`), `path` such as
  /// `v1/queues` or `v1/iam/audit?limit=20`, and an optional JSON `body`
  /// (sent on standard input). Answers the response body, JSON as text.
  public static func call(
    method: String, path: String, body: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> String {
    try call("call", HSRACSRequest(region: region, path: path, method: method, body: body), on: machine)
  }

  /// The options of `apply`, set in any order: `HSRACS.Apply().dryRun(true)`.
  public struct Apply: HSRRequest, Equatable {
    /// Only report the plan; change nothing.
    public var dryRun: Bool = false
    /// Delete what the spec's collections hold but it does not declare.
    public var prune: Bool = false
    /// The region; the computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// Applies a declarative spec from the Work folder (`acs apply -f`): a
  /// `{"resources": [...]}` file whose resources are created in order,
  /// `${kind.name}` resolving to earlier ids; existing names are skipped
  /// (or updated with `"update": true`). Run it with
  /// `apply(spec: path, HSRACS.Apply().dryRun(true))` first; the options'
  /// `prune` deletes what the spec does not declare.
  public static func apply(spec path: String, _ options: Apply = Apply(), on machine: String? = nil) throws
    -> HSRACSApplyResult
  {
    try call(
      "apply",
      HSRACSRequest(region: options.region, localPath: path, dryRun: options.dryRun, prune: options.prune),
      on: machine)
  }

  static func call<Response: Decodable>(
    _ operation: String, _ request: HSRACSRequest, on machine: String?
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: "acs", operation: operation, request: request, on: machine, as: Response.self)
  }
}
