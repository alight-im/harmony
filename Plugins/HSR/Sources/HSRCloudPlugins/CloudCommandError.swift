import Foundation

/// Why a cloud App's HSR plugin could not answer a call, in words a person
/// (or the model) can act on.
public enum CloudCommandError: Error, Equatable, Sendable, LocalizedError {
  /// The CLI exited with a failure; `output` is what it printed.
  case failed(tool: String, command: String, exitCode: Int32, output: String)
  /// The CLI answered something that is not the shape the call expects.
  case unexpectedOutput(tool: String, command: String, reason: String)
  /// The answer was larger than the host keeps, so its start was cut.
  case outputTooLarge(tool: String, command: String)
  /// A value the call needs is missing.
  case missingArgument(String)
  /// A value would be read as an option, a path outside the Work folder or
  /// a malformed name.
  case invalidArgument(name: String, value: String, reason: String)
  /// No region of that name is published by the control plane.
  case unknownRegion(String, known: [String])
  /// The plugin has no such operation.
  case unsupported(app: String, operation: String)

  public var errorDescription: String? {
    switch self {
    case .failed(let tool, let command, let exitCode, let output):
      "`\(tool) \(command)` failed with exit code \(exitCode): \(output.trimmingCharacters(in: .whitespacesAndNewlines))"
    case .unexpectedOutput(let tool, let command, let reason):
      "`\(tool) \(command)` answered something unexpected: \(reason)"
    case .outputTooLarge(let tool, let command):
      "`\(tool) \(command)` answered more than the host keeps; ask for less (a smaller limit, a prefix or a filter)."
    case .missingArgument(let name): "The call needs \(name)."
    case .invalidArgument(let name, let value, let reason): "\(name) \"\(value)\" is invalid: \(reason)."
    case .unknownRegion(let region, let known):
      "No region is called \(region); the control plane publishes: \(known.isEmpty ? "none" : known.joined(separator: ", "))."
    case .unsupported(let app, let operation): "\(app) does not support the operation \(operation)."
    }
  }
}
