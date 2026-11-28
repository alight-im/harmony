// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).
#if HSR_PLUGIN_MODULE
  import HarmonyHSR
#endif

/// Typed AWS operations, answered by the AWS App (`aws`), whose HSR plugin
/// runs the AWS CLI v2 on the computer with JSON output and answers typed
/// values. Every function takes `region:` and `profile:` (nil: the
/// profile's region, the default credential chain) and an optional `on:`
/// machine (PLUGIN_ARCHITECTURE.md, Calls on another machine). Credentials
/// come from the computer's environment, `~/.aws` profiles and SSO cache,
/// never from arguments. Nothing destructive happens by default: terminate,
/// delete and remove are functions of their own.
public enum HSRAWS {
  /// Who the credentials are: account, ARN and user id
  /// (`sts get-caller-identity`).
  public static func identity(
    region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> HSRAWSIdentity {
    try call("identity", HSRAWSRequest(region: region, profile: profile), on: machine)
  }

  static func call<Response: Decodable>(
    _ operation: String, _ request: HSRAWSRequest, on machine: String?
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: "aws", operation: operation, request: request, on: machine, as: Response.self)
  }
}
