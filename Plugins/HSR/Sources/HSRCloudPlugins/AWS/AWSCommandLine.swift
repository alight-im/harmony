import Foundation
import HarmonyHSR

/// One AWS call's `aws` processes: the AWS CLI v2 with JSON output, no
/// pager, no auto-prompt and bounded network timeouts, in the request's
/// region and profile. Credentials come from the computer (environment,
/// `~/.aws` profiles and SSO cache), never from arguments.
struct AWSCommandLine {
  /// The bound on one `aws` process, unless a call needs longer.
  static let timeoutSeconds: Int64 = 120

  let region: String?
  let profile: String?
  let run: (CloudCommand) throws -> HSRCommandResult

  init(_ request: HSRAWSRequest, run: @escaping (CloudCommand) throws -> HSRCommandResult) throws {
    region = try request.region.map { try CloudArgument.name($0, "region") }
    profile = try request.profile.map { try CloudArgument.name($0, "profile") }
    self.run = run
  }

  /// The arguments every call ends with.
  func common(region override: String? = nil) -> [String] {
    var arguments = ["--output", "json", "--no-cli-pager", "--cli-connect-timeout", "10", "--cli-read-timeout", "60"]
    if let region = override ?? region { arguments += ["--region", region] }
    if let profile { arguments += ["--profile", profile] }
    return arguments
  }

  /// Runs `aws arguments…` and answers what it printed.
  func output(
    _ arguments: [String], input: Data? = nil, region override: String? = nil, timeoutSeconds: Int64 = timeoutSeconds
  ) throws -> String {
    let command = CloudCommand(
      arguments: arguments + common(region: override), environment: ["AWS_PAGER": "", "AWS_CLI_AUTO_PROMPT": "off"],
      input: input, timeoutSeconds: timeoutSeconds)
    let result = try run(command)
    let summary = arguments.prefix(2).joined(separator: " ")
    if result.output.hasPrefix("[Earlier output omitted") { throw CloudCommandError.outputTooLarge(tool: "aws", command: summary) }
    guard result.succeeded else {
      throw CloudCommandError.failed(tool: "aws", command: summary, exitCode: result.exitCode, output: result.output)
    }
    return result.output
  }

  /// `aws arguments…` decoded as `type`.
  func decode<Value: Decodable>(
    _ type: Value.Type, _ arguments: [String], input: Data? = nil, region override: String? = nil
  ) throws -> Value {
    let text = try output(arguments, input: input, region: override)
    return try Self.decode(type, from: text, command: arguments.prefix(2).joined(separator: " "))
  }

  /// `text` decoded as `type`, its keys read as camelCase.
  static func decode<Value: Decodable>(_ type: Value.Type, from text: String, command: String) throws -> Value {
    do {
      return try AWSKeys.decoder.decode(type, from: Data(text.utf8))
    } catch {
      throw CloudCommandError.unexpectedOutput(tool: "aws", command: command, reason: "it is not a \(Value.self): \(error)")
    }
  }
}
