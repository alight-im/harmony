#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Why an adapter could not read or write its system.
public enum VersionControlAdapterError: Error, Sendable, Equatable, LocalizedError {
  /// The host keeps at most 1 MiB of a command's output, so a longer JSON
  /// answer arrives cut and cannot be read.
  static let largestOutput = 1_048_576

  case commandFailed(String, Int32, String)
  case unreadableOutput(String, String)
  case outputTooLarge(String)
  case unsupportedChange(String)

  public var errorDescription: String? {
    switch self {
    case .commandFailed(let command, let status, let output):
      "`\(command)` failed with status \(status): \(output)"
    case .unreadableOutput(let executable, let error): "\(executable)'s answer could not be read: \(error)"
    case .outputTooLarge(let executable):
      "\(executable)'s answer is larger than the 1 MiB the host keeps: the change is too large to review."
    case .unsupportedChange(let reason): reason
    }
  }
}
