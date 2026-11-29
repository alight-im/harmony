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

  /// The options of `invokeFunction`, set in any order:
  /// `HSRACS.InvokeFunction().version("3").waitSeconds(120)`.
  public struct InvokeFunction: HSRRequest, Equatable {
    /// A version number or alias; the live version when nil.
    public var version: String?
    /// How long to wait for the invocation to finish.
    public var waitSeconds: Int = 30
    /// The region; the computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// The filters of `invocations`, set in any order:
  /// `HSRACS.Invocations().function("resize").state("failed")`.
  public struct Invocations: HSRRequest, Equatable {
    /// Only this function's invocations.
    public var function: String?
    /// Only those in this state: `queued`, `running`, `completed`, `failed`.
    public var state: String?
    /// At most this many, the newest.
    public var limit: Int = 50
    /// The region; the computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// The options of `logs`, set in any order: `HSRACS.Logs().filter("error").tail(50)`.
  public struct Logs: HSRRequest, Equatable {
    /// Only the last this many lines.
    public var tail: Int = 200
    /// Only the lines containing this, ignoring case.
    public var filter: String?
    /// The region; the computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// Invokes a function with `payload` and waits up to the options'
  /// `waitSeconds` for it to finish; the answer is still `queued` or
  /// `running` when the wait lapses:
  /// `invokeFunction("resize", payload: json, HSRACS.InvokeFunction().waitSeconds(120))`.
  /// The payload goes on standard input, never in the process's arguments.
  public static func invokeFunction(
    _ id: String, payload: String = "", _ options: InvokeFunction = InvokeFunction(), on machine: String? = nil
  ) throws -> HSRACSInvocation {
    try call(
      "functions.invoke",
      HSRACSRequest(
        region: options.region, id: id, version: options.version, payload: payload, waitSeconds: options.waitSeconds),
      on: machine)
  }

  /// The newest invocations, all or those the filter selects: a worker's
  /// results and errors. `invocations(HSRACS.Invocations().function("resize").state("failed"))`.
  public static func invocations(_ filter: Invocations = Invocations(), on machine: String? = nil) throws
    -> [HSRACSInvocation]
  {
    try call(
      "invocations.list",
      HSRACSRequest(region: filter.region, state: filter.state, function: filter.function, limit: filter.limit),
      on: machine)
  }

  /// Every log stream of the region, with how many events each holds. An
  /// instance's console is the stream `instances/<id>`.
  public static func logStreams(region: String? = nil, on machine: String? = nil) throws -> [HSRACSLogStream] {
    try call("logs.streams", HSRACSRequest(region: region), on: machine)
  }

  /// A log stream's last lines, the options' `tail` of them, only those
  /// containing its `filter` (ignoring case) when given:
  /// `logs(group: "instances", stream: id, HSRACS.Logs().filter("error"))`.
  public static func logs(
    group: String, stream: String, _ options: Logs = Logs(), on machine: String? = nil
  ) throws -> [String] {
    try call(
      "logs.read",
      HSRACSRequest(region: options.region, group: group, stream: stream, tail: options.tail, filter: options.filter),
      on: machine)
  }
}
