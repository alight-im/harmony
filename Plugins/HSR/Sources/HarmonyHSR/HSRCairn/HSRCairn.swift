// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRCairn` module's
// interface from it, and the App's plugin shares its types.

/// Typed Cairn operations. Harmony uses Cairn as its source control system.
/// Each takes an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on
/// another machine).
public enum HSRCairn {
  /// Syncs the Work folder's Cairn workspace, reporting conflicts and
  /// other failures in the command result.
  public static func sync(on machine: String? = nil) throws -> HSRCommandResult {
    try call("sync", HSRPackageRequest(), on: machine)
  }

  /// The Work folder's changed files against its workspace's base, 40 lines
  /// a page; the last line says which page comes next.
  public static func status(page: Int = 1, on machine: String? = nil) throws -> HSRCommandResult {
    try call("status", HSRPackageRequest(page: page), on: machine)
  }

  /// The Work folder's changes as a diff, 40 lines a page.
  public static func diff(page: Int = 1, on machine: String? = nil) throws -> HSRCommandResult {
    try call("diff", HSRPackageRequest(page: page), on: machine)
  }

  /// The changeset requests open in a repository, 40 lines a page.
  public static func changesets(workspace: String, page: Int = 1, on machine: String? = nil) throws -> HSRCommandResult {
    try call("changesets", HSRPackageRequest(package: workspace, page: page), on: machine)
  }

  /// One page of 25 open requests, most recently updated first. Pass the
  /// last line's cursor as `after` to continue without relisting the backlog.
  public static func recentChangesets(workspace: String, after: String? = nil, on machine: String? = nil) throws -> HSRCommandResult {
    try call("recentChangesets", HSRPackageRequest(package: workspace, product: after), on: machine)
  }

  /// Service owners can read this server's traffic since restart. The
  /// report ranks HTTP routes by response MB when available, otherwise by
  /// request count. Each page contains at most 40 report lines.
  public static func traffic(page: Int = 1, on machine: String? = nil) throws -> HSRCommandResult {
    try call("traffic", HSRPackageRequest(page: page), on: machine)
  }

  /// Indexed language counts for a repository path, or a request's signed delta.
  /// Blank and comment lines can be excluded from the displayed totals. An
  /// indexing response means counts are not ready, rather than zero.
  public static func stats(_ request: HSRCairnStatsRequest, on machine: String? = nil) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "cairn", operation: "stats", request: request, on: machine, as: HSRCommandResult.self)
  }

  /// One changeset request's files and approval state, to read before
  /// approving it, 40 lines a page.
  public static func review(workspace: String, id: String, page: Int = 1, on machine: String? = nil) throws
    -> HSRCommandResult
  {
    try call("review", HSRPackageRequest(package: workspace, product: id, page: page), on: machine)
  }

  /// Approves a changeset request; once every file is approved it lands.
  public static func approve(workspace: String, id: String, on machine: String? = nil) throws -> HSRCommandResult {
    try call("approve", HSRPackageRequest(package: workspace, product: id), on: machine)
  }

  /// Lands an approved changeset request on main.
  public static func land(workspace: String, id: String, on machine: String? = nil) throws -> HSRCommandResult {
    try call("land", HSRPackageRequest(package: workspace, product: id), on: machine)
  }

  /// Pushes the named paths (all changes when empty) as a changeset request
  /// titled by what it holds, stacked onto `changeset` when given.
  public static func push(
    title: String, paths: [String] = [], onto changeset: String? = nil, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("push", HSRPackageRequest(package: changeset, product: title, arguments: paths), on: machine)
  }

  private static func call(_ operation: String, _ request: HSRPackageRequest, on machine: String?) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "cairn", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}

/// A repository statistics lookup; request deltas and snapshots are distinct selections.
public struct HSRCairnStatsRequest: HSRRequest {
  /// Repository identifier.
  public var workspace: String = ""
  /// Optional repository-relative path.
  public var path: String? = nil
  /// Optional stable language identifier.
  public var language: String? = nil
  /// Include blank lines in the displayed total.
  public var includeBlank: Bool = true
  /// Include comment lines in the displayed total.
  public var includeComments: Bool = true
  /// A landed sequence for a historical snapshot.
  public var sequence: UInt64? = nil
  /// A changeset request whose signed delta is requested.
  public var changeset: UInt64? = nil
  /// An optional revision of that changeset request.
  public var revision: UInt64? = nil
  /// The page of the command's answer, starting at one.
  public var page: Int = 1
  /// Creates a request with default filters and no repository selected.
  public init() {}
}
