import Foundation

/// Chooses the installed version-control App and keeps its actual failure.
enum WorkspaceSyncRunner {
  struct Result: Sendable {
    var exitCode: Int32
    var output: String
  }

  static func run(
    installed: Set<String>, sync: @Sendable (String) async throws -> Result
  ) async throws -> String {
    var notCairn: String?
    if installed.contains("cairn") {
      let result = try await sync("cairn")
      if result.exitCode == 0 { return success("Cairn", result.output) }
      // Cairn has no marker in the Work folder: its daemon identifies the
      // workspace. Only its explicit not-a-workspace answer permits Git.
      guard result.output.contains("is not inside a Cairn workspace") else {
        throw Failure.command("Cairn", result.exitCode, result.output)
      }
      notCairn = result.output
    }
    if installed.contains("git") {
      let result = try await sync("git")
      guard result.exitCode == 0 else { throw Failure.command("Git", result.exitCode, result.output) }
      return success("Git", result.output)
    }
    if let notCairn { throw Failure.noGit(notCairn) }
    throw Failure.noApp
  }

  private static func success(_ name: String, _ output: String) -> String {
    let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
    return detail.isEmpty ? "Workspace synced with \(name)." : "Workspace synced with \(name).\n\(detail)"
  }

  enum Failure: LocalizedError, Equatable {
    case noApp
    case noGit(String)
    case command(String, Int32, String)
    case host(String, String)
    case invalidAnswer(String)

    var errorDescription: String? {
      switch self {
      case .noApp: "No installed Cairn or Git App can sync this Work folder."
      case .noGit(let output): "Cairn did not recognize the folder and the Git App is not installed: \(output)"
      case .command(let app, let code, let output): "\(app) sync failed (exit \(code)): \(output)"
      case .host(let app, let reason): "\(app) sync could not run: \(reason)"
      case .invalidAnswer(let app): "\(app) sync returned an unreadable host answer."
      }
    }
  }
}
