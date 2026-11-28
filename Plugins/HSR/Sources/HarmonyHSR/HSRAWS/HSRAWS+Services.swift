// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// Cognito, Lightsail, SSM parameters and Cost Explorer.
extension HSRAWS {
  /// The region's Cognito user pools.
  public static func userPools(
    region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSUserPool] {
    try call("cognito.pools", HSRAWSRequest(region: region, profile: profile), on: machine)
  }

  /// A user pool's users, at most `limit`, optionally matching a Cognito
  /// `filter` such as `email ^= "ana"`.
  public static func cognitoUsers(
    poolId: String, filter: String? = nil, limit: Int = 60, region: String? = nil, profile: String? = nil,
    on machine: String? = nil
  ) throws -> [HSRAWSCognitoUser] {
    try call(
      "cognito.users",
      HSRAWSRequest(region: region, profile: profile, limit: limit, filter: filter, poolId: poolId), on: machine)
  }

  /// The region's Lightsail instances.
  public static func lightsailInstances(
    region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSLightsailInstance] {
    try call("lightsail.instances", HSRAWSRequest(region: region, profile: profile), on: machine)
  }

  /// The SSM parameters under `path` (`/` for the root), `recursive` into
  /// sub-paths. `SecureString` values are left out.
  public static func parameters(
    path: String = "/", recursive: Bool = true, region: String? = nil, profile: String? = nil,
    on machine: String? = nil
  ) throws -> [HSRAWSParameter] {
    try call(
      "ssm.parameters", HSRAWSRequest(region: region, profile: profile, recursive: recursive, path: path), on: machine)
  }

  /// One SSM parameter. A `SecureString`'s value is only answered with
  /// `decrypt: true`; ask for it only when the person wants the value.
  public static func parameter(
    _ name: String, decrypt: Bool = false, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> HSRAWSParameter {
    try call("ssm.get", HSRAWSRequest(region: region, profile: profile, name: name, decrypt: decrypt), on: machine)
  }

  /// Writes an SSM parameter (`String`, `StringList` or `SecureString`);
  /// `overwrite` replaces an existing one. The value goes on standard input.
  public static func putParameter(
    _ name: String, value: String, type: String = "SecureString", overwrite: Bool = false, region: String? = nil,
    profile: String? = nil, on machine: String? = nil
  ) throws -> HSRAWSParameterVersion {
    try call(
      "ssm.put",
      HSRAWSRequest(
        region: region, profile: profile, name: name, value: value, parameterType: type, overwrite: overwrite),
      on: machine)
  }

  /// Unblended cost from `start` up to `end` (YYYY-MM-DD, `end` excluded),
  /// by `MONTHLY` or `DAILY` period, split by service when `byService`.
  public static func costSummary(
    start: String, end: String, granularity: String = "MONTHLY", byService: Bool = true, profile: String? = nil,
    on machine: String? = nil
  ) throws -> [HSRAWSCostPeriod] {
    try call(
      "ce.summary",
      HSRAWSRequest(profile: profile, start: start, end: end, granularity: granularity, groupByService: byService),
      on: machine)
  }
}
