import Foundation

/// A failure the tool reports to the user and exits non-zero on.
public enum ToolError: Error, LocalizedError, Equatable {
  /// Signals and process inspection are not implemented on this platform.
  case unsupportedPlatform(String)
  /// `harmonyd` has not been built yet.
  case serverNotBuilt(URL)
  /// `harmonyd` exited right after starting.
  case serverExitedAtStartup(log: URL, lastLines: [String])
  /// A process would not exit even after SIGKILL.
  case wouldNotStop(pid: Int32)
  /// An external command exited with a non-zero status.
  case commandFailed(command: String, status: Int32)
  /// An external program is not installed.
  case programMissing(name: String, hint: String)
  /// A build target cannot be built here.
  case targetUnavailable(target: String, reason: String)
  /// An environment variable is not in the saved settings.
  case variableNotSet(String)
  /// An environment variable name is not usable in the env file.
  case invalidVariableName(String)
  /// A build did not produce the artifact it should have.
  case artifactMissing(String)
  /// Cleaning up after a failure failed too: what failed, then the failure that came first.
  case cleanupFailed(String, after: String)

  public var errorDescription: String? {
    switch self {
    case .unsupportedPlatform(let what):
      "\(what) is not supported on this platform."
    case .serverNotBuilt(let url):
      "harmonyd is not built (\(url.path)); run `alight build harmony --platform server`."
    case .serverExitedAtStartup(let log, let lines):
      "harmonyd exited right after starting; see \(log.path)."
        + (lines.isEmpty ? "" : "\n" + lines.map { "  " + $0 }.joined(separator: "\n"))
    case .wouldNotStop(let pid):
      "pid \(pid) would not stop."
    case .commandFailed(let command, let status):
      "`\(command)` failed with status \(status)."
    case .programMissing(let name, let hint):
      "\(name) is not installed." + (hint.isEmpty ? "" : " \(hint)")
    case .targetUnavailable(let target, let reason):
      "Cannot build \(target): \(reason)"
    case .variableNotSet(let key):
      "\(key) is not set."
    case .invalidVariableName(let key):
      "\(key) is not a valid variable name."
    case .artifactMissing(let what):
      "The build did not produce \(what)."
    case .cleanupFailed(let what, let failure):
      "\(failure) (cleaning up failed too: \(what))"
    }
  }
}
