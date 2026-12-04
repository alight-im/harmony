#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// Runs one command line program for an adapter: a fixed argument array,
/// never a shell string, and bytes for standard input. In a plugin it is the
/// host's `process.run` (``HSRProcessCommandRunner``); tests give recorded
/// answers.
public protocol VersionControlCommandRunner: Sendable {
  /// Runs `executable` with `arguments` in `directory` (relative to the
  /// Work folder; nil for the folder itself) and answers its exit status and
  /// output.
  func run(_ executable: String, _ arguments: [String], in directory: String?, input: Data?) throws -> HSRCommandResult
}

extension VersionControlCommandRunner {
  /// Runs a command and answers its output, or throws with it when the
  /// command fails.
  func output(_ executable: String, _ arguments: [String], in directory: String? = nil, input: Data? = nil) throws
    -> String
  {
    let result = try run(executable, arguments, in: directory, input: input)
    guard result.succeeded else {
      throw VersionControlAdapterError.commandFailed(
        // The subcommand and its first operands; never free text, such as a
        // comment's body, which can be long.
        ([executable] + arguments.prefix(3)).joined(separator: " "), result.exitCode,
        String(result.output.suffix(2_000)))
    }
    return result.output
  }

  /// Runs a command whose output is JSON and decodes it.
  func json<Value: Decodable>(
    _ type: Value.Type, _ executable: String, _ arguments: [String], in directory: String? = nil
  ) throws -> Value {
    let text = try output(executable, arguments, in: directory)
    guard text.utf8.count < VersionControlAdapterError.largestOutput else {
      throw VersionControlAdapterError.outputTooLarge(executable)
    }
    do { return try JSONDecoder().decode(Value.self, from: Data(text.utf8)) } catch {
      throw VersionControlAdapterError.unreadableOutput(executable, "\(error)")
    }
  }
}

/// The host's `process.run`, for a plugin running in Harmony.
public struct HSRProcessCommandRunner: VersionControlCommandRunner {
  /// How long one command may run.
  public static let timeoutSeconds: Int64 = 120

  /// Keeps `gh`'s update notices and prompts out of the output its answers
  /// are read from.
  static let environment = ["GH_NO_UPDATE_NOTIFIER": "1", "GH_PROMPT_DISABLED": "1"]

  public init() {}

  /// Whether a command only reads a change. Never one of `git`'s: a
  /// repository's own configuration can make it run a program.
  static func isReadOnly(_ executable: String, _ arguments: [String]) -> Bool {
    let words = arguments.filter { !$0.hasPrefix("-") }
    switch executable {
    case "cairn":
      return arguments.count == 4 && words.count == 3 && arguments[0] == "review" && arguments[3] == "--json"
    case "gh":
      return arguments == ["api", "user", "--jq", ".login"]
        || (arguments.count > 2 && arguments[0] == "pr" && ["view", "diff"].contains(arguments[1])
          && !arguments[2].hasPrefix("-") && !arguments.contains("--web"))
    default: return false
    }
  }

  public func run(_ executable: String, _ arguments: [String], in directory: String?, input: Data?) throws
    -> HSRCommandResult
  {
    try HSRProcess.run(
      executable, arguments, in: directory, environment: Self.environment, input: input,
      timeoutSeconds: Self.timeoutSeconds, readOnly: Self.isReadOnly(executable, arguments))
  }
}
