#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HSRText
import HarmonyHSR

/// Reads what the AWS CLI prints when a call fails into an ``AWSError``:
/// AWS's own error (`An error occurred (InvalidInstanceID.NotFound) when
/// calling the DescribeInstances operation: …`), the CLI refusing the
/// input, missing or expired credentials, a failed waiter.
enum AWSCLIFailure {
  static func error(_ result: HSRCommandResult, service: String, operation: String) -> AWSError {
    let output = result.output.trimmingWhitespaceAndNewlines()
    if let match = output.firstMatch(of: #/An error occurred \(([^)]+)\) when calling the [A-Za-z0-9]+ operation[^:]*: ?([\s\S]*)/#) {
      return AWSError(
        kind: .service, code: String(match.1), service: service, operation: operation,
        message: String(match.2).trimmingWhitespaceAndNewlines())
    }
    // `contains` would be full Foundation's here, which an App's module does
    // not link.
    func says(_ phrase: String) -> Bool { output.firstRange(of: phrase) != nil }
    if says("Parameter validation failed") || says("Invalid type for parameter") || says("Unknown parameter")
      || result.exitCode == 252
    {
      return AWSError(kind: .invalidInput, code: "ParamValidation", service: service, operation: operation, message: output)
    }
    if says("Waiter ") && says(" failed") {
      return AWSError(kind: .waiterFailed, code: "WaiterFailed", service: service, operation: operation, message: output)
    }
    let credentials = [
      "Unable to locate credentials", "Token has expired", "SSO session", "SSO Token", "ExpiredToken",
      "The config profile", "could not be found", "InvalidClientTokenId",
    ]
    if result.exitCode == 253 || credentials.contains(where: says) {
      return AWSError(kind: .credentials, service: service, operation: operation, message: output)
    }
    return AWSError(
      kind: .cli, code: "ExitCode\(result.exitCode)", service: service, operation: operation,
      message: output.isEmpty ? "aws exited with \(result.exitCode) and printed nothing" : output)
  }

  /// The JSON of a successful call's output, without anything the CLI
  /// printed before it (a warning on standard error shares the stream).
  static func json(_ output: String) -> String {
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    guard let start = lines.firstIndex(where: { $0.hasPrefix("{") || $0.hasPrefix("[") }) else { return output }
    return lines[start...].joined(separator: "\n")
  }
}
