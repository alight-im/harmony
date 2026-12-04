import ACSResponses
#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HSRText
import HSRAWSCatalog
import HarmonyHSR
import Kten

/// The AWS App's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps, AWS):
/// answers the functions of the AWS App's script interface. Each service
/// group's function is the operation `<cli service> <cli operation>` (or
/// `<cli service> wait <waiter>`) whose request is the operation's input in
/// AWS's member names, with the call's settings under `hsr.` keys
/// (``AWSCallSettings``): the plugin takes those out and runs `aws <service>
/// <operation> --cli-input-json file://<input>` with the rest, as JSON, in a
/// private file the host writes, never in the arguments, and answers the
/// CLI's JSON output as Kten (``AWSJSONTree``). Not standard input: the CLI reads the input parameter twice (its
/// file loader, then `--cli-input-json`), and a pipe's second read is empty,
/// which failed every call with "Invalid JSON received" (aws-cli 2.38). `call` does the same for any
/// operation by name, `s3.*` runs the `aws s3` transfers and `costSummary`
/// sums Cost Explorer's answer. It refuses a destructive operation unless
/// the request says the person confirmed it. `run` runs one process on the
/// host; the plugin passes `HSRProcess.run`, tests a stub with recorded output.
public enum AWSPlugin {
  /// Answers `operation` for its request in `payload`, both in HSR's
  /// encoding (``HSRWire``); only the CLI's own input and output are JSON.
  ///
  /// - Throws: ``AWSError`` with AWS's error code when the CLI fails.
  public static func handle(
    _ operation: String, payload: Data, run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> Data {
    switch operation {
    case "call":
      let request = try HSRWire.decode(HSRAWSCallRequest.self, from: payload)
      let output = try call(
        service: request.service, command: [request.operation], input: Data(request.input.utf8),
        settings: Settings(region: request.region, profile: request.profile, confirmed: request.confirmed), run: run)
      return try HSRWire.encode(output)
    case "s3.copy", "s3.presign", "s3.remove":
      let request = try HSRWire.decode(HSRAWSTransferRequest.self, from: payload)
      return try HSRWire.encode(transfer(operation, request, run: run))
    case "costSummary":
      let request = try HSRWire.decode(AWSCostSummaryRequest.self, from: payload)
      return try HSRWire.encode(costSummary(request, run: run))
    default:
      let words = operation.split(separator: " ").map(String.init)
      guard words.count == 2 || (words.count == 3 && words[1] == "wait") else {
        throw CloudCommandError.unsupported(app: "AWS", operation: operation)
      }
      let (input, settings) = try split(payload)
      let output = try call(service: words[0], command: Array(words.dropFirst()), input: input, settings: settings, run: run)
      return try answer(output, service: words[0], operation: words.last ?? "")
    }
  }

  /// A call's settings, taken out of its request.
  struct Settings {
    var region: String?
    var profile: String?
    var confirmed = false
    var maxItems: Int?
    var download: String?
    var upload: String?
    var uploadArgument: String?
    var timeoutSeconds: Int?
  }

  /// The CLI's input JSON of a typed request (Kten, ``HSRWire``) without
  /// its `hsr.` keys, and the settings those keys held.
  ///
  /// - Throws: ``CloudCommandError`` when the request is not a structure
  ///   or a setting is not of its type; the decoder's error for bytes that
  ///   are not Kten.
  static func split(_ payload: Data) throws -> (input: Data, settings: Settings) {
    guard case .object(var object) = try KtenBinaryCodec.decode(payload) else {
      throw CloudCommandError.invalidArgument(name: "request", value: "", reason: "it is not a structure")
    }
    func take<Value: Decodable>(_ setting: AWSCallSettings, as type: Value.Type) throws -> Value? {
      guard let value = object.removeValue(forKey: setting.key), value != .null else { return nil }
      do {
        return try KtenDecoder().decode(type, from: value)
      } catch {
        throw CloudCommandError.invalidArgument(
          name: setting.key, value: "", reason: ACSProblem.undecodable("\(Value.self)", error, status: 0).reason)
      }
    }
    let settings = Settings(
      region: try take(.region, as: String.self), profile: try take(.profile, as: String.self),
      confirmed: try take(.confirmed, as: Bool.self) ?? false, maxItems: try take(.maxItems, as: Int.self),
      download: try take(.download, as: String.self), upload: try take(.upload, as: String.self),
      uploadArgument: try take(.uploadArgument, as: String.self),
      timeoutSeconds: try take(.timeoutSeconds, as: Int.self))
    for key in object.keys where key.hasPrefix("hsr.") { object.removeValue(forKey: key) }
    return (try JSONEncoder().encode(AWSJSONTree(.object(object))), settings)
  }

  /// The CLI's JSON output as the operation's Kten answer: an empty output
  /// is an empty structure.
  ///
  /// - Throws: ``AWSError`` when the CLI printed what is not JSON.
  static func answer(_ output: String, service: String, operation: String) throws -> Data {
    let tree: AWSJSONTree
    do {
      tree = try JSONDecoder().decode(AWSJSONTree.self, from: Data((output.isEmpty ? "{}" : output).utf8))
    } catch {
      throw AWSError(
        kind: .unexpectedOutput, service: service, operation: operation,
        message: "The AWS CLI printed what is not JSON: \(error)")
    }
    return try KtenBinaryCodec.encode(tree.value)
  }

  /// One CLI call: `aws <service> <command…> --cli-input-json`, the input
  /// in the host's private input file; answers its JSON output.
  static func call(
    service: String, command: [String], input: Data, settings: Settings,
    run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> String {
    let service = try commandName(service, "service")
    let command = try command.map { try commandName($0, "operation") }
    let operation = command.last ?? ""
    let isWaiter = command.first == "wait"
    if !isWaiter, AWSOperationSafety.isDestructive(cliOperation: operation), !settings.confirmed {
      throw AWSError(
        kind: .confirmationRequired, service: service, operation: operation,
        message: "\(operation) is destructive: ask the person, then pass confirmed: true.")
    }
    let aws = try AWSCommandLine(region: settings.region, profile: settings.profile, run: run)
    var arguments = [service] + command + ["--cli-input-json", "file://" + HSRProcessRequest.inputFilePlaceholder]
    if let maxItems = settings.maxItems { arguments += ["--max-items", String(max(1, maxItems))] }
    if let upload = settings.upload {
      let argument = settings.uploadArgument ?? ""
      guard argument.hasPrefix("--"), argument.dropFirst(2).allSatisfy({ $0.isLowercase || $0.isNumber || $0 == "-" })
      else { throw CloudCommandError.invalidArgument(name: "upload argument", value: argument, reason: "it is not an option name") }
      arguments += [argument, try CloudArgument.workPath(upload, "upload file")]
    }
    if let download = settings.download { arguments.append(try CloudArgument.workPath(download, "download file")) }
    let timeout = Int64(max(30, min(settings.timeoutSeconds ?? Int(AWSCommandLine.timeoutSeconds), 3600)))
    let readOnly = try settings.upload == nil && AWSOperationSafety.isReadOnly(service: service, command: command)
      && !decrypts(input)
    let result = try aws.result(
      arguments, input: input, inputAsFile: true, timeoutSeconds: timeout, readOnly: readOnly)
    if result.output.hasPrefix("[Earlier output omitted") {
      throw AWSError(
        kind: .unexpectedOutput, code: "OutputTooLarge", service: service, operation: operation,
        message: "The answer was larger than the host keeps; ask for less (maxItems, a prefix or a filter).")
    }
    guard result.succeeded else { throw AWSCLIFailure.error(result, service: service, operation: operation) }
    return AWSCLIFailure.json(result.output).trimmingWhitespaceAndNewlines()
  }

  /// Whether an input asks for a stored secret in the clear, as Systems
  /// Manager's `WithDecryption` does.
  private static func decrypts(_ input: Data) throws -> Bool {
    struct Decryption: Decodable {
      let asks: Bool?
      enum CodingKeys: String, CodingKey { case asks = "WithDecryption" }
    }
    return try JSONDecoder().decode(Decryption.self, from: input).asks == true
  }

  /// `aws s3 cp` (multipart as needed), `aws s3 presign` and `aws s3 rm`:
  /// answers what the CLI printed.
  static func transfer(
    _ operation: String, _ request: HSRAWSTransferRequest, run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> String {
    let aws = try AWSCommandLine(region: request.region, profile: request.profile, run: run)
    let command = operation.split(separator: ".").last.map(String.init) ?? operation
    var arguments: [String]
    // Copying out of S3 into the Work folder changes nothing in AWS.
    var readOnly = false
    switch operation {
    case "s3.copy":
      readOnly = request.source?.hasPrefix("s3://") == true && request.destination?.hasPrefix("s3://") != true
      arguments = ["s3", "cp", try s3Side(request.source, "source"), try s3Side(request.destination, "destination"), "--only-show-errors"]
      if request.recursive { arguments.append("--recursive") }
    case "s3.presign":
      let expires = max(1, min(request.expiresIn ?? 3600, 7 * 24 * 3600))
      arguments = ["s3", "presign", try s3URI(request.source), "--expires-in", String(expires)]
    default:
      guard request.confirmed else {
        throw AWSError(
          kind: .confirmationRequired, service: "s3", operation: "rm",
          message: "Removing S3 objects is destructive: ask the person, then pass confirmed: true.")
      }
      arguments = ["s3", "rm", try s3URI(request.source), "--only-show-errors"]
      if request.recursive { arguments.append("--recursive") }
    }
    let result = try aws.result(arguments, timeoutSeconds: 3600, readOnly: readOnly)
    guard result.succeeded else { throw AWSCLIFailure.error(result, service: "s3", operation: command) }
    return result.output.trimmingWhitespaceAndNewlines()
  }

  /// Cost Explorer's unblended cost (`aws ce get-cost-and-usage`, which
  /// answers only in us-east-1), summed into numbers.
  static func costSummary(
    _ request: AWSCostSummaryRequest, run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> [HSRAWSCostPeriod] {
    let input = AWSCostRequest(start: request.start, end: request.end, granularity: request.granularity, byService: request.byService)
    let output = try call(
      service: "ce", command: ["get-cost-and-usage"], input: try JSONEncoder().encode(input),
      settings: Settings(region: "us-east-1", profile: request.profile), run: run)
    return (try JSONDecoder().decode(AWSCostResponse.self, from: Data(output.utf8)).resultsByTime ?? []).map(\.period)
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
