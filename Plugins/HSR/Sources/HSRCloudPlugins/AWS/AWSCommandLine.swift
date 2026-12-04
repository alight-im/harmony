#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// One AWS call's `aws` process: the AWS CLI v2 with JSON output, no pager,
/// no auto-prompt and bounded network timeouts, in the request's region and
/// profile. Credentials come from the computer (environment, `~/.aws`
/// profiles and SSO cache), never from arguments.
struct AWSCommandLine {
  /// The bound on one `aws` process, unless a call needs longer.
  static let timeoutSeconds: Int64 = 300
  /// How long to wait for one address of a service to connect. The CLI waits
  /// this long for each address, on each of its 3 attempts, so a region that
  /// does not answer and has 8 addresses takes 24 times this to fail.
  static let connectSeconds = "3"

  let region: String?
  let profile: String?
  let run: (CloudCommand) throws -> HSRCommandResult

  init(region: String?, profile: String?, run: @escaping (CloudCommand) throws -> HSRCommandResult) throws {
    self.region = try region.map { try CloudArgument.name($0, "region") }
    self.profile = try profile.map { try CloudArgument.name($0, "profile") }
    self.run = run
  }

  /// The arguments every call ends with.
  var common: [String] {
    var arguments = ["--output", "json", "--no-cli-pager", "--cli-connect-timeout", Self.connectSeconds, "--cli-read-timeout", "60"]
    if let region { arguments += ["--region", region] }
    if let profile { arguments += ["--profile", profile] }
    return arguments
  }

  /// Runs `aws arguments…` and answers its exit status and output.
  /// `readOnly` marks a run that only reads (``AWSOperationSafety/isReadOnly(service:command:)``).
  func result(
    _ arguments: [String], input: Data? = nil, inputAsFile: Bool = false, timeoutSeconds: Int64 = timeoutSeconds,
    readOnly: Bool = false
  ) throws -> HSRCommandResult {
    try run(
      CloudCommand(
        arguments: arguments + common, environment: ["AWS_PAGER": "", "AWS_CLI_AUTO_PROMPT": "off"], input: input,
        timeoutSeconds: timeoutSeconds, inputAsFile: inputAsFile, readOnly: readOnly))
  }
}
