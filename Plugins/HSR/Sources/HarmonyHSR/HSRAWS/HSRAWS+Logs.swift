// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// CloudWatch Logs and Lambda.
extension HSRAWS {
  /// Log groups whose name starts with `prefix`, at most `limit`.
  public static func logGroups(
    prefix: String? = nil, limit: Int = 100, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSLogGroup] {
    try call("logs.groups", HSRAWSRequest(region: region, profile: profile, prefix: prefix, limit: limit), on: machine)
  }

  /// A log group's events of the last `sinceMinutes` minutes, oldest first,
  /// at most `limit`, only those matching the CloudWatch `filter` pattern
  /// when given (such as `ERROR` or `{ $.level = "error" }`).
  public static func logEvents(
    group: String, filter: String? = nil, sinceMinutes: Int = 15, limit: Int = 200, region: String? = nil,
    profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSLogEvent] {
    try call(
      "logs.events",
      HSRAWSRequest(
        region: region, profile: profile, limit: limit, group: group, filter: filter, sinceMinutes: sinceMinutes),
      on: machine)
  }

  /// Every Lambda function, at most `limit`.
  public static func lambdaFunctions(
    limit: Int = 200, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> [HSRAWSLambdaFunction] {
    try call("lambda.functions", HSRAWSRequest(region: region, profile: profile, limit: limit), on: machine)
  }

  /// Invokes a Lambda function synchronously with a JSON `payload` (sent on
  /// standard input) and answers its response.
  public static func invokeLambda(
    _ name: String, payload: String = "{}", region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) throws -> HSRAWSLambdaInvocation {
    try call("lambda.invoke", HSRAWSRequest(region: region, profile: profile, name: name, payload: payload), on: machine)
  }
}
