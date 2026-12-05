#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One KCode daemon operation. HSR never forwards arbitrary flags, a command
/// string, program arguments, file destinations or a log-follow subscription.
public struct HSRKCodeJobCommand: Sendable {
  /// The operations available to scripts through the KCode plugin.
  public enum Operation: String, Sendable {
    case startBuild, startTest, startABSBuild, startABSTest, startWorkflow
    case jobs, status, logs, cancel
  }

  /// Always run from Work so the daemon can enforce the same folder for every call.
  public let directory = "."
  /// Arguments passed individually to the host's kcode executable.
  public let arguments: [String]
  private let answer: Answer

  private enum Answer: Sendable {
    case identifier, list, status(String), command
  }

  /// Validate a typed script request before launching the host process.
  public init(operation: Operation, payload: Data) throws {
    switch operation {
    case .startBuild:
      let request = try HSRWire.decode(HSRKCode.Build.self, from: payload)
      arguments = try Self.local("build", request) + Self.submission(request.package)
      answer = .identifier
    case .startTest:
      let request = try HSRWire.decode(HSRKCode.Test.self, from: payload)
      guard let filter = request.filter, HSRKCodeOutpost.focused(filter) else { throw JobError.filter }
      arguments = try Self.local("test", request) + ["--filter", filter] + Self.submission(request.package)
      answer = .identifier
    case .startABSBuild:
      let request = try HSRWire.decode(HSRKCode.ABSBuild.self, from: payload)
      guard !request.dryRun else { throw JobError.dryRun }
      arguments = try HSRKCodeOutpost.build(request) + Self.submission(request.package)
      answer = .identifier
    case .startABSTest:
      let request = try HSRWire.decode(HSRKCode.ABSTest.self, from: payload)
      guard HSRKCodeOutpost.focused(request.filter) else { throw JobError.filter }
      let peer = try HSRKCodeOutpost.peer(request.outpost)
      let options = try HSRKCodeOutpost.options(jobs: request.jobs, edits: request.edits)
      let flags = ["test", "--build-system", "abs", "--no-kios", "--filter", request.filter, "--outpost", peer]
      arguments = try flags + options + Self.submission(request.package)
      answer = .identifier
    case .startWorkflow:
      let request = try HSRWire.decode(HSRKCode.StartWorkflow.self, from: payload)
      guard request.confirmed else {
        throw HSRToolError.missingArgument("the person's approval to run this Work folder's workflow on ABS")
      }
      let name = try HSRKCodeWorkflow.checkedName(request.name)
      arguments = ["workflow", name, "--build-system", "abs", "--work-folder", ".", "--detach"]
      answer = .identifier
    case .jobs:
      guard try HSRWire.decode(String.self, from: payload).isEmpty else { throw JobError.list }
      arguments = ["status", "--kten", "--work-folder", "."]
      answer = .list
    case .status, .logs, .cancel:
      let id = try Self.identifier(HSRWire.decode(String.self, from: payload))
      if operation == .status {
        arguments = ["status", id, "--kten", "--work-folder", "."]
        answer = .status(id)
      } else {
        arguments = [operation.rawValue, id, "--work-folder", "."]
        answer = .command
      }
    }
  }

  /// Convert KCode's response into the type declared in the script API.
  /// Reject a mismatched status rather than reporting another job's result.
  public func response(to result: HSRCommandResult) throws -> Data {
    func line() throws -> String {
      guard result.succeeded else { throw JobError.rejected(result) }
      let parts = result.output.split(maxSplits: 1, whereSeparator: \.isWhitespace)
      guard parts.count == 1, let first = parts.first else { throw JobError.output }
      return String(first)
    }
    switch answer {
    case .identifier:
      return try HSRWire.encode(Self.identifier(line()))
    case .list, .status:
      guard let data = try Data(base64Encoded: line()) else { throw JobError.output }
      let jobs = try HSRWire.decode([HSRKCode.Job].self, from: data)
      for job in jobs { _ = try Self.identifier(job.id) }
      if case .status(let id) = answer {
        guard jobs.count == 1, let job = jobs.first, job.id == id else { throw JobError.mismatch }
        return try HSRWire.encode(job)
      }
      return try HSRWire.encode(jobs)
    case .command:
      return try HSRWire.encode(result)
    }
  }

  private static func identifier(_ value: String) throws -> String {
    guard value.utf8.count == 36, let uuid = UUID(uuidString: value), uuid.uuidString.lowercased() == value else {
      throw JobError.identifier
    }
    return value
  }

  private static func submission(_ package: String) throws -> [String] {
    ["--package", try HSRKCodeOutpost.folder(package), "--work-folder", ".", "--detach"]
  }

  private static func local(_ verb: String, _ request: some LocalSelection) throws -> [String] {
    guard request.product == nil || request.target == nil else { throw JobError.selection }
    var arguments = [verb, "--configuration", request.configuration == .debug ? "Debug" : "Release"]
    if let product = request.product { arguments += ["--product", try HSRKCodeOutpost.name(product)] }
    if let target = request.target { arguments += ["--target", try HSRKCodeOutpost.name(target)] }
    if let sdk = request.sdk { arguments += ["--sdk", try HSRToolName.checked(sdk)] }
    if let destination = request.destination {
      guard !destination.isEmpty, !destination.hasPrefix("-"), destination.utf8.count <= 1024,
            destination.utf8.allSatisfy({ $0 >= 32 && $0 != 127 }) else { throw JobError.destination }
      arguments += ["--destination", destination]
    }
    return arguments
  }
}

private protocol LocalSelection {
  var configuration: HSRKCode.Configuration { get }
  var product: String? { get }
  var target: String? { get }
  var sdk: String? { get }
  var destination: String? { get }
}

extension HSRKCode.Build: LocalSelection {}
extension HSRKCode.Test: LocalSelection {}

private enum JobError: Error, CustomStringConvertible {
  case filter, dryRun, list, identifier, output, mismatch, selection, destination
  case rejected(HSRCommandResult)

  var description: String {
    switch self {
    case .filter: "Choose a named test, suite or Suite/method. Separate multiple names with |."
    case .dryRun: "Use absBuild for a preview. Remove dryRun to start a background build."
    case .list: "Use jobs() for recent jobs or status(id) for a single job."
    case .identifier: "Use the lowercase UUID returned by KCode when the job started."
    case .output: "KCode returned an unreadable job response. Check the installed KCode version."
    case .mismatch: "KCode returned no matching job. Check jobs() on the submitting computer."
    case .selection: "Select one product or one target for the background job."
    case .destination: "Enter a KCode destination without options or control characters."
    case .rejected(let result): "KCode refused the job request. \(result)"
    }
  }
}
