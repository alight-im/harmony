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
