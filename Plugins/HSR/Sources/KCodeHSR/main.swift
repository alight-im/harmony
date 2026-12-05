#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// KCode's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): kcode
// operations for the `HSRKCode` script module, run as `kcode` host processes
// in the package's folder.
HarmonyHSRPlugin.run { request in
  if request.operation == "downloadRuntime" {
    let export = try HSRWire.decode(HSRKCode.DownloadRuntime.self, from: request.payload)
    return try HSRWire.encode(HSRRemoteCall.call(
      plugin: "HSR", operation: "kcode.downloadRuntime", request: export, as: HSRCommandResult.self))
  }
  if let operation = HSRKCodeAdministration.Operation(rawValue: request.operation) {
    let process = try HSRKCodeAdministration(operation: operation, payload: request.payload).process
    let result = try HSRProcess.run(process.executable, process.arguments, in: process.directory,
                                    showsOutput: process.showsOutput == true, readOnly: process.readOnly == true)
    if operation == .workflows { return try HSRWire.encode(HSRKCodeAdministration.workflowNames(result)) }
    return try HSRWire.encode(result)
  }
  if let operation = HSRKCodeWorkflow.Operation(rawValue: request.operation) {
    let arguments: [String]
    switch operation {
    case .absWorkflow:
      arguments = try HSRKCodeWorkflow.arguments(for: HSRWire.decode(HSRKCode.ABSWorkflow.self, from: request.payload))
    case .workflow:
      arguments = try HSRKCodeWorkflow.arguments(for: HSRWire.decode([String].self, from: request.payload))
    }
    return try HSRWire.encode(
      HSRProcess.run("kcode", arguments, in: ".", showsOutput: false, readOnly: false))
  }
  if let operation = HSRKCodeJobCommand.Operation(rawValue: request.operation) {
    let command = try HSRKCodeJobCommand(operation: operation, payload: request.payload)
    // Job summaries and logs may contain private build details. Keep them out
    // of live output and reserve every daemon control for the person's session.
    let result = try HSRProcess.run(
      "kcode", command.arguments, in: command.directory, showsOutput: false, readOnly: false)
    return try command.response(to: result)
  }
  if request.operation == "absBuild" || request.operation == "absTest" {
    let command = try HSRKCodeOutpost(operation: request.operation, payload: request.payload)
    // Both calls can inspect local source edits. Never authorize them as read-only Bot calls.
    return try HSRWire.encode(
      try HSRProcess.run(command.executable, command.arguments, in: command.directory, readOnly: false))
  }
  let input = try HSRWire.decode(KcodeRequest.self, from: request.payload)
  let arguments = try KcodeArguments.arguments(for: request.operation, input)
  let folder = request.operation == "build" || request.operation == "test" || request.operation == "run"
    ? try KcodeArguments.relativePath(input.package ?? ".") : "."
  do {
    return try HSRWire.encode(try HSRProcess.run("kcode", arguments, in: folder, readOnly: ["sdkList", "doctor"].contains(request.operation)))
  } catch where "\(error)".contains("unavailable: kcode") {
    throw KcodeError.kcodeMissing
  }
}

/// The fields of the `HSRKCode` module's requests (Apps/KCode/HSRKCode/HSRKCode.swift),
/// each absent where its operation has none.
struct KcodeRequest: Codable, Sendable {
  var package: String?
  var product: String?
  var target: String?
  var configuration: String?
  var destination: String?
  var sdk: String?
  var filter: String?
  var arguments: [String]?
  var tree: String?
  var out: String?
}

enum KcodeError: Error, CustomStringConvertible {
  case kcodeMissing
  var description: String { "KCode needs `kcode` on PATH." }
}

/// The `kcode` argument arrays of the operations.
enum KcodeArguments {
  static func arguments(for operation: String, _ request: KcodeRequest) throws -> [String] {
    switch operation {
    case "build", "run", "test":
      var arguments = [operation, "-c", try configuration(request.configuration)]
      if let name = request.product { arguments += ["--product", try HSRToolName.checked(name)] }
      if let name = request.target { arguments += ["--target", try HSRToolName.checked(name)] }
      if let destination = request.destination { arguments += ["--destination", try value(destination)] }
      if let sdk = request.sdk { arguments += ["--sdk", try value(sdk)] }
      if operation == "test", let filter = request.filter { arguments += ["--filter", try value(filter)] }
      if operation == "run", let program = request.arguments, !program.isEmpty { arguments += ["--"] + program }
      return arguments
    case "kiosBuild":
      var arguments = ["kios", "build", "-c", try configuration(request.configuration)]
      if let tree = request.tree { arguments += ["--tree", try relativePath(tree)] }
      if let out = request.out { arguments += ["--out", try relativePath(out)] }
      return arguments
    case "sdkList":
      return ["sdk", "list", "--json"]
    case "doctor":
      return ["doctor"]
    default:
      throw HSRToolError.unsupported(app: "KCode", operation: operation)
    }
  }

  /// `Debug` or `Release`, kcode's spelling.
  static func configuration(_ value: String?) throws -> String {
    try HSRToolName.configuration(value) == "release" ? "Release" : "Debug"
  }

  /// A free-form value (a destination, an SDK name or a filter) that can
  /// never be read as an option.
  static func value(_ value: String) throws -> String {
    guard !value.isEmpty, !value.hasPrefix("-"), !value.unicodeScalars.contains("\n") else { throw HSRToolError.invalidName(value) }
    return value
  }

  /// A path relative to the Work folder that does not climb out of it.
  static func relativePath(_ path: String) throws -> String {
    guard !path.hasPrefix("/"), !path.hasPrefix("~"), !path.hasPrefix("-"),
          !path.split(separator: "/").contains("..")
    else { throw HSRToolError.pathOutsideWork(path) }
    return path
  }
}
