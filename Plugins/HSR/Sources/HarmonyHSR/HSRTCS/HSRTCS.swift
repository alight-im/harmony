// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).
#if HSR_PLUGIN_MODULE
  import HarmonyHSR
#endif

/// Typed Tessera Cloud Services operations, answered by the TCS App
/// (`tcs`), whose HSR plugin runs the `tcs` CLI on the computer. Every
/// region is its own control plane: each function takes `region:` (a name
/// from ``HSRTCS/regions(on:)`` or a control plane URL; nil for the default
/// one), while identity (users, keys, policies) is the same in every region.
/// Each also takes an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls
/// on another machine). Credentials come from the computer: `TCS_ADDRESS`
/// and `TCS_TOKEN`, or `~/.tcs/config.json`.
public enum HSRTCS {
  /// The caller's identity on the control plane: who the credentials are.
  public static func whoami(region: String? = nil, on machine: String? = nil) throws -> HSRTCSIdentity {
    try call("whoami", HSRTCSRequest(region: region), on: machine)
  }

  /// Whether the control plane answers its health check, and the
  /// configuration it advertises.
  public static func status(region: String? = nil, on machine: String? = nil) throws -> HSRTCSStatus {
    try call("status", HSRTCSRequest(region: region), on: machine)
  }

  /// Every region and its control plane, from `GET v1/system/regions`: any
  /// control plane answers for all of them.
  public static func regions(on machine: String? = nil) throws -> [HSRTCSRegion] {
    try call("regions", HSRTCSRequest(), on: machine)
  }

  /// Any control-plane call, for what no typed function covers: `method`
  /// (`GET`, `POST`, `PUT`, `PATCH`, `DELETE`), `path` such as
  /// `v1/queues` or `v1/iam/audit?limit=20`, and an optional JSON `body`
  /// (sent on standard input). Answers the response body, JSON as text.
  public static func call(
    method: String, path: String, body: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> String {
    try call("call", HSRTCSRequest(region: region, path: path, method: method, body: body), on: machine)
  }

  /// Applies a declarative spec from the Work folder (`tcs apply -f`): a
  /// `{"resources": [...]}` file whose resources are created in order,
  /// `${kind.name}` resolving to earlier ids; existing names are skipped
  /// (or updated with `"update": true`). `dryRun` only reports the plan;
  /// `prune` deletes what the spec's collections hold but it does not declare.
  public static func apply(
    spec path: String, dryRun: Bool = false, prune: Bool = false, region: String? = nil,
    on machine: String? = nil
  ) throws -> HSRTCSApplyResult {
    try call(
      "apply", HSRTCSRequest(region: region, localPath: path, dryRun: dryRun, prune: prune), on: machine)
  }

  static func call<Response: Decodable>(
    _ operation: String, _ request: HSRTCSRequest, on machine: String?
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: "tcs", operation: operation, request: request, on: machine, as: Response.self)
  }
}
