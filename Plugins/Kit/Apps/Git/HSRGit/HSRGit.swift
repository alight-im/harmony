/// Operations on the Git repository in the Work folder.
public enum HSRGit {
  /// Pulls the configured upstream with `git pull --ff-only`; a conflict or
  /// a non-fast-forward is returned as a failed command with its output.
  public static func sync(on machine: String? = nil) throws -> HSRCommandResult {
    try HSRRemoteCall.call(
      plugin: "git", operation: "sync", request: HSRPackageRequest(), on: machine, as: HSRCommandResult.self)
  }
}
