// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRHarmonyServer` module's
// interface from it, and the App's plugin shares its types.

/// Named server and build commands for Harmony's internal maker App.
/// This API is separate from the public `HSRHarmony` access gate.
public enum HSRHarmonyServer {
  /// A target accepted by `harmony build`.
  public enum Target: String, Codable, Sendable {
    case server
    case mac
    case catalyst
    case ios
  }

  /// Builds the named Harmony targets, or all targets when `targets` is empty.
  public static func build(
    targets: [Target] = [], release: Bool = false, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("build", HSRHarmonyServerRequest(targets: targets, release: release), on: machine)
  }

  /// Shows harmonyd's state on the production box.
  public static func status(json: Bool = false, on machine: String? = nil) throws -> HSRCommandResult {
    try call("status", HSRHarmonyServerRequest(json: json), on: machine)
  }

  /// The options of `logs`, set in any order:
  /// `HSRHarmonyServer.Logs().grep("error").since("-2h")`.
  public struct Logs: HSRRequest, Equatable {
    /// How far back, as `journalctl --since` reads it: `-10min`, `-2h`,
    /// `2026-11-29 10:00`.
    public var since: String = "-10min"
    /// Only the lines matching this pattern.
    public var grep: String?
    /// At most this many lines, the newest.
    public var lines: Int = 200
    /// Answer the journal's JSON lines instead of text.
    public var json: Bool = false

    public init() {}
  }

  /// Reads harmonyd's journal on the production box:
  /// `logs(HSRHarmonyServer.Logs().grep("error").since("-2h"))`.
  public static func logs(_ request: Logs = Logs(), on machine: String? = nil) throws -> HSRCommandResult {
    try call(
      "logs", HSRHarmonyServerRequest(json: request.json, since: request.since, grep: request.grep, lines: request.lines),
      on: machine)
  }

  /// The options of `usage`, set in any order:
  /// `HSRHarmonyServer.Usage().since("7d").by("cause")`.
  public struct Usage: HSRRequest, Equatable {
    /// How far back: `30m`, `6h`, `7d`, `2w` or an ISO 8601 time.
    public var since: String = "24h"
    /// Group by `purpose`, `model`, `provider`, `login`, `conversation`,
    /// `reply`, `day`, `hour`, `outcome` or `cause`.
    public var by: String = "purpose"
    /// Only this conversation: an id, the start of one, or a title fragment.
    public var conversation: String?
    /// Only requests for this purpose: `reply`, `work`, `subagent`,
    /// `compaction`, `title`, `memory`, `proxy` or `other`.
    public var purpose: String?
    /// How many of the costliest requests to list.
    public var top: Int = 10
    /// Every request instead of a report.
    public var calls: Bool = false
    /// Answer JSON (the whole report) instead of text.
    public var json: Bool = false

    public init() {}
  }

  /// What the account's model requests cost, what for, which subscription
  /// window points they used, and why the prompt cache broke
  /// (docs/USAGE.md): `usage(HSRHarmonyServer.Usage().since("7d").by("cause"))`.
  public static func usage(_ request: Usage = Usage(), on machine: String? = nil) throws -> HSRCommandResult {
    try call(
      "usage",
      HSRHarmonyServerRequest(
        json: request.json, since: request.since, by: request.by, conversation: request.conversation,
        purpose: request.purpose, top: request.top, calls: request.calls),
      on: machine)
  }

  /// Builds harmonyd for Linux, deploys it, and rolls back if it does not become healthy.
  public static func deploy(on machine: String? = nil) throws -> HSRCommandResult {
    try call("deploy", HSRHarmonyServerRequest(), on: machine)
  }

  /// Restarts harmonyd on the production box and waits until it is healthy.
  public static func restart(on machine: String? = nil) throws -> HSRCommandResult {
    try call("restart", HSRHarmonyServerRequest(), on: machine)
  }

  /// Stops harmonyd on the production box.
  public static func stop(on machine: String? = nil) throws -> HSRCommandResult {
    try call("stop", HSRHarmonyServerRequest(), on: machine)
  }

  /// Starts harmonyd on the production box and waits until it is healthy.
  public static func start(on machine: String? = nil) throws -> HSRCommandResult {
    try call("start", HSRHarmonyServerRequest(), on: machine)
  }

  /// Restores the previous harmonyd binary and waits until it is healthy.
  public static func rollback(on machine: String? = nil) throws -> HSRCommandResult {
    try call("rollback", HSRHarmonyServerRequest(), on: machine)
  }

  /// Checks whether harmonyd is active and listening, and counts recent errors.
  public static func health(since: String = "-10min", json: Bool = false, on machine: String? = nil) throws
    -> HSRCommandResult
  {
    try call("health", HSRHarmonyServerRequest(json: json, since: since), on: machine)
  }

  /// Lists harmonyd environment variable names without returning their values.
  public static func environmentNames(json: Bool = false, on machine: String? = nil) throws -> HSRCommandResult {
    try call("environmentNames", HSRHarmonyServerRequest(json: json), on: machine)
  }

  /// Sets one server environment variable. Its value is sent to the CLI on standard input, not as an argument.
  public static func setEnvironment(
    name: String, value: String, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("setEnvironment", HSRHarmonyServerRequest(name: name, value: value), on: machine)
  }

  /// Removes one server environment variable by name.
  public static func unsetEnvironment(name: String, on machine: String? = nil) throws -> HSRCommandResult {
    try call("unsetEnvironment", HSRHarmonyServerRequest(name: name), on: machine)
  }

  private static func call(
    _ operation: String, _ request: HSRHarmonyServerRequest, on machine: String?
  ) throws -> HSRCommandResult {
    try HSRRemoteCall.call(
      plugin: "harmony-server", operation: operation, request: request, on: machine,
      as: HSRCommandResult.self)
  }
}

/// The typed input shared by the script SDK and the maker App's prebuilt plugin.
public struct HSRHarmonyServerRequest: Codable, Sendable {
  public var targets: [HSRHarmonyServer.Target]?
  public var release: Bool?
  public var json: Bool?
  public var since: String?
  public var grep: String?
  public var lines: Int?
  public var name: String?
  public var value: String?
  public var by: String?
  public var conversation: String?
  public var purpose: String?
  public var top: Int?
  public var calls: Bool?

  public init(
    targets: [HSRHarmonyServer.Target]? = nil, release: Bool? = nil, json: Bool? = nil,
    since: String? = nil, grep: String? = nil, lines: Int? = nil, name: String? = nil, value: String? = nil,
    by: String? = nil, conversation: String? = nil, purpose: String? = nil, top: Int? = nil, calls: Bool? = nil
  ) {
    self.targets = targets
    self.release = release
    self.json = json
    self.since = since
    self.grep = grep
    self.lines = lines
    self.name = name
    self.value = value
    self.by = by
    self.conversation = conversation
    self.purpose = purpose
    self.top = top
    self.calls = calls
  }
}