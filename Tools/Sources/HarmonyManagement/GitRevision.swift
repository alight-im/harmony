import Foundation

/// The commit of a source checkout, for `status`.
public enum GitRevision {
  /// The short commit hash (with `-dirty` for local changes), or nil when
  /// git is missing or `directory` is not a checkout.
  ///
  /// - Throws: Any other failure of running git.
  public static func current(in directory: URL) async throws -> String? {
    func git(_ arguments: [String]) async throws -> [String]? {
      do {
        return try await ProcessRunner.output(of: Command(executable: "git", arguments: arguments, directory: directory))
      } catch ToolError.programMissing {
        return nil  // No git: there is no revision to show.
      } catch ToolError.commandFailed {
        return nil  // git refused: `directory` is not a checkout.
      }
    }
    guard let hash = try await git(["rev-parse", "--short", "HEAD"])?.first else { return nil }
    let dirty = try await git(["status", "--porcelain", "--untracked-files=no"])?.isEmpty == false
    return dirty ? "\(hash)-dirty" : hash
  }
}
