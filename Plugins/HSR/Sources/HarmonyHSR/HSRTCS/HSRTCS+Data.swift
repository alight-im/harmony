// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// Managed databases and secrets.
extension HSRTCS {
  /// The region's managed KwiftDB clusters, optionally only one project's.
  public static func databases(
    project: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> [HSRTCSDatabase] {
    try call("databases.list", HSRTCSRequest(region: region, project: project), on: machine)
  }

  /// One managed KwiftDB cluster: its endpoint and state.
  public static func database(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRTCSDatabase {
    try call("databases.get", HSRTCSRequest(region: region, id: id), on: machine)
  }

  /// The region's secrets, without their values, optionally only one project's.
  public static func secrets(project: String? = nil, region: String? = nil, on machine: String? = nil) throws -> [HSRTCSSecret] {
    try call("secrets.list", HSRTCSRequest(region: region, project: project), on: machine)
  }

  /// Stores `value` as the secret `name`: a new version when the project
  /// already has a secret of that name, else a new secret. The value goes
  /// to `tcs` on standard input, never in its arguments, and is not answered.
  public static func putSecret(
    name: String, value: String, project: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> HSRTCSSecret {
    try call("secrets.put", HSRTCSRequest(region: region, project: project, name: name, value: value), on: machine)
  }

  /// A secret's newest value, in clear. Only call it when the person asked
  /// for the value; never print it otherwise.
  public static func revealSecret(_ id: String, region: String? = nil, on machine: String? = nil) throws -> String {
    try call("secrets.reveal", HSRTCSRequest(region: region, id: id), on: machine)
  }
}
