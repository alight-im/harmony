import Foundation
import HSRAWSCatalog
import HarmonyHSR

/// The AWS App's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): runs
/// the calls the generated service modules make (`aws <service> <operation>
/// --cli-input-json`, input on standard input) and the `aws s3` transfers
/// the models do not describe. It refuses a destructive operation unless the
/// request says the person confirmed it. `run` runs one process on the host;
/// the plugin passes `HSRProcess.run`, tests a stub with recorded output.
public enum AWSPlugin {
  /// Answers `operation` for its request in `payload`, as JSON.
  public static func handle(
    _ operation: String, payload: Data, run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    switch operation {
    case "call":
      let request = try JSONDecoder().decode(HSRAWSCallRequest.self, from: payload)
      return try encoder.encode(call(request, run: run))
    case "s3.copy", "s3.presign", "s3.remove":
      let request = try JSONDecoder().decode(HSRAWSTransferRequest.self, from: payload)
      return try encoder.encode(transfer(operation, request, run: run))
    default:
      throw CloudCommandError.unsupported(app: "AWS", operation: operation)
    }
  }

  /// One CLI call; a failure is answered as an ``AWSError``, not thrown,
  /// so the script gets AWS's error code.
  static func call(_ request: HSRAWSCallRequest, run: @escaping (CloudCommand) throws -> HSRCommandResult) throws -> HSRAWSCallAnswer {
    let service = try commandName(request.service, "service")
    let operation = try commandName(request.operation, "operation")
    if !request.waiter, AWSOperationSafety.isDestructive(cliOperation: operation), !request.confirmed {
      return HSRAWSCallAnswer(error: AWSError(
        kind: .confirmationRequired, service: service, operation: operation,
        message: "\(operation) is destructive: ask the person, then pass confirmed: true."))
    }
    let aws = try AWSCommandLine(region: request.region, profile: request.profile, run: run)
    var arguments = request.waiter ? [service, "wait", operation] : [service, operation]
    arguments += ["--cli-input-json", "file:///dev/stdin"]
    if let upload = request.upload {
      guard upload.argument.hasPrefix("--"), upload.argument.dropFirst(2).allSatisfy({ $0.isLowercase || $0.isNumber || $0 == "-" })
      else { throw CloudCommandError.invalidArgument(name: "upload argument", value: upload.argument, reason: "it is not an option name") }
      arguments += [upload.argument, try CloudArgument.workPath(upload.file, "upload file")]
    }
    if let download = request.download { arguments.append(try CloudArgument.workPath(download, "download file")) }
    let timeout = Int64(max(30, min(request.timeoutSeconds ?? Int(AWSCommandLine.timeoutSeconds), 3600)))
    let result = try aws.result(arguments, input: Data(request.input.utf8), timeoutSeconds: timeout)
    if result.output.hasPrefix("[Earlier output omitted") {
      return HSRAWSCallAnswer(error: AWSError(
        kind: .unexpectedOutput, code: "OutputTooLarge", service: service, operation: operation,
        message: "The answer was larger than the host keeps; ask for less (a smaller page, a prefix or a filter)."))
    }
    guard result.succeeded else { return HSRAWSCallAnswer(error: AWSCLIFailure.error(result, service: service, operation: operation)) }
    return HSRAWSCallAnswer(output: AWSCLIFailure.json(result.output))
  }

  /// `aws s3 cp` (multipart as needed), `aws s3 presign` and `aws s3 rm`.
  static func transfer(
    _ operation: String, _ request: HSRAWSTransferRequest, run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> HSRAWSCallAnswer {
    let aws = try AWSCommandLine(region: request.region, profile: request.profile, run: run)
    let command = operation.split(separator: ".").last.map(String.init) ?? operation
    var arguments: [String]
    switch operation {
    case "s3.copy":
      arguments = ["s3", "cp", try s3Side(request.source, "source"), try s3Side(request.destination, "destination"), "--only-show-errors"]
      if request.recursive { arguments.append("--recursive") }
    case "s3.presign":
      let expires = max(1, min(request.expiresIn ?? 3600, 7 * 24 * 3600))
      arguments = ["s3", "presign", try s3URI(request.source), "--expires-in", String(expires)]
    default:
      guard request.confirmed else {
        return HSRAWSCallAnswer(error: AWSError(
          kind: .confirmationRequired, service: "s3", operation: "rm",
          message: "Removing S3 objects is destructive: ask the person, then pass confirmed: true."))
      }
      arguments = ["s3", "rm", try s3URI(request.source), "--only-show-errors"]
      if request.recursive { arguments.append("--recursive") }
    }
    let result = try aws.result(arguments, timeoutSeconds: 3600)
    guard result.succeeded else { return HSRAWSCallAnswer(error: AWSCLIFailure.error(result, service: "s3", operation: command)) }
    return HSRAWSCallAnswer(output: result.output.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  /// A CLI command or operation name: lowercase letters, digits and `-`.
  private static func commandName(_ value: String, _ name: String) throws -> String {
    guard !value.isEmpty, !value.hasPrefix("-"), value.allSatisfy({ ($0.isLetter && $0.isLowercase) || $0.isNumber || $0 == "-" }) else {
      throw CloudCommandError.invalidArgument(name: name, value: value, reason: "use the CLI's name, such as describe-instances")
    }
    return value
  }

  private static func s3URI(_ value: String?) throws -> String {
    let uri = try CloudArgument.plain(value, "S3 URI")
    guard uri.hasPrefix("s3://"), uri.count > 5 else {
      throw CloudCommandError.invalidArgument(name: "S3 URI", value: uri, reason: "it must start with s3://")
    }
    return uri
  }

  /// One side of `aws s3 cp`: an `s3://` URI or a Work-folder path.
  private static func s3Side(_ value: String?, _ name: String) throws -> String {
    if let value, value.hasPrefix("s3://") { return try s3URI(value) }
    return try CloudArgument.workPath(value, name)
  }
}
