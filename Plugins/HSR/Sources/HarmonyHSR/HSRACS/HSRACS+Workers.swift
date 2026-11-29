// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Workers (serverless Swift functions), their invocations and logs.
extension HSRACS {
  /// The region's worker functions, optionally only one project's.
  public static func functions(
    project: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> [HSRACSFunction] {
    try call("functions.list", HSRACSRequest(region: region, project: project), on: machine)
  }

  /// One worker function with its versions and aliases.
  public static func function(_ id: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSFunction {
    try call("functions.get", HSRACSRequest(region: region, id: id), on: machine)
  }

  /// Publishes the function's next numbered version, from new `code` (a
  /// storage ARN) or from its current code. Deploy it with `deployFunction`.
  public static func publishFunctionVersion(
    _ id: String, code: String? = nil, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSFunction {
    try call("functions.publish", HSRACSRequest(region: region, id: id, code: code), on: machine)
  }

  /// Makes `version` the function's live version.
  public static func deployFunction(
    _ id: String, version: Int, region: String? = nil, on machine: String? = nil
  ) throws -> HSRACSFunction {
    try call("functions.deploy", HSRACSRequest(region: region, id: id, version: String(version)), on: machine)
  }

  /// Invokes a function and waits up to `waitSeconds` for it to finish; the
  /// answer is still `queued` or `running` when the wait lapses. `version` is
  /// a number or an alias, the live version when nil. The payload goes on
  /// standard input, never in the process's arguments.
  public static func invokeFunction(
    _ id: String, payload: String = "", version: String? = nil, waitSeconds: Int = 30, region: String? = nil,
    on machine: String? = nil
  ) throws -> HSRACSInvocation {
    try call(
      "functions.invoke",
      HSRACSRequest(region: region, id: id, version: version, payload: payload, waitSeconds: waitSeconds),
      on: machine)
  }

  /// The newest invocations, optionally only one function's or those in
  /// one `state` (`queued`, `running`, `completed`, `failed`): a worker's
  /// results and errors.
  public static func invocations(
    function: String? = nil, state: String? = nil, limit: Int = 50, region: String? = nil, on machine: String? = nil
  ) throws -> [HSRACSInvocation] {
    try call(
      "invocations.list", HSRACSRequest(region: region, state: state, function: function, limit: limit), on: machine)
  }

  /// Every log stream of the region, with how many events each holds. An
  /// instance's console is the stream `instances/<id>`.
  public static func logStreams(region: String? = nil, on machine: String? = nil) throws -> [HSRACSLogStream] {
    try call("logs.streams", HSRACSRequest(region: region), on: machine)
  }

  /// A log stream's last `tail` lines, only those containing `filter`
  /// (ignoring case) when it is given.
  public static func logs(
    group: String, stream: String, tail: Int = 200, filter: String? = nil, region: String? = nil,
    on machine: String? = nil
  ) throws -> [String] {
    try call(
      "logs.read", HSRACSRequest(region: region, group: group, stream: stream, tail: tail, filter: filter),
      on: machine)
  }
}
