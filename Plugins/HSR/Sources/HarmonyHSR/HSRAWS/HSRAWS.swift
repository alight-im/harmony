// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if HSR_PLUGIN_MODULE
  import HarmonyHSR
#endif
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// AWS for Work scripts. Every AWS service the computer's AWS CLI knows has
/// its own module (`import HSRAWSEC2`, `HSRAWSS3`, `HSRAWSIAM`, …) with a
/// typed function per operation: `try await EC2(region: "us-east-1").instances().collect()`.
/// This module holds discovery (which services and operations exist), a
/// generic call, and the transfers and summaries the service APIs lack.
/// Credentials stay on the computer; destructive calls need `confirmed: true`.
public enum HSRAWS {
  /// Every AWS service with its module and how many tools it has.
  public static func services(on machine: String? = nil) throws -> [AWSServiceInfo] {
    try HSRRemoteCall.call(plugin: "HSR", operation: "tools.awsServices", request: [String](), on: machine, as: [AWSServiceInfo].self)
  }

  /// The operations and waiters of a service, named by its Swift type
  /// (`EC2`), model name (`ec2`) or CLI command (`s3api`).
  public static func operations(service: String, on machine: String? = nil) throws -> [AWSOperationInfo] {
    try HSRRemoteCall.call(plugin: "HSR", operation: "tools.awsOperations", request: [service], on: machine, as: [AWSOperationInfo].self)
  }

  /// One operation's declaration and documentation, by its Swift name
  /// (`stopInstances`), AWS name (`StopInstances`) or CLI name (`stop-instances`).
  public static func describe(service: String, operation: String, on machine: String? = nil) throws -> AWSOperationInfo {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "tools.awsDescribe", request: [service, operation], on: machine, as: AWSOperationInfo.self)
  }

  /// Any operation by its CLI names (`call(service: "ec2", operation:
  /// "describe-regions")`) with `input` as JSON in AWS's member names; the
  /// CLI checks the input against the model before calling AWS. Answers
  /// the output as JSON text. Prefer the typed modules; this is for what
  /// they make awkward. Destructive operations need `confirmed: true`.
  public static func call(
    service: String, operation: String, input: String = "{}", region: String? = nil, profile: String? = nil,
    confirmed: Bool = false, on machine: String? = nil
  ) async throws -> String {
    let context = AWSContext(region: region, profile: profile, machine: machine)
    return try context.perform(
      HSRAWSCallRequest(service: service, operation: operation, input: input, region: region, profile: profile, confirmed: confirmed))
  }

  /// Copies between S3 and the Work folder, or within S3 (`aws s3 cp`):
  /// each side an `s3://bucket/key` URI or a Work-folder path; large files
  /// go up in parts by themselves. `recursive` copies everything under a
  /// prefix. Overwrites the destination.
  public static func copy(
    from source: String, to destination: String, recursive: Bool = false, region: String? = nil,
    profile: String? = nil, on machine: String? = nil
  ) async throws {
    _ = try transfer("s3.copy", HSRAWSTransferRequest(
      source: source, destination: destination, recursive: recursive, region: region, profile: profile), on: machine)
  }

  /// A presigned GET URL for an `s3://` object, valid `expiresIn` seconds
  /// (at most 7 days): anyone holding it can read the object.
  public static func presign(
    _ uri: String, expiresIn: Int = 3600, region: String? = nil, profile: String? = nil, on machine: String? = nil
  ) async throws -> String {
    try transfer("s3.presign", HSRAWSTransferRequest(source: uri, expiresIn: expiresIn, region: region, profile: profile), on: machine)
  }

  /// Deletes an `s3://` object, or with `recursive` every object under the
  /// prefix (`aws s3 rm`). Destructive: pass `confirmed: true` only after
  /// the person agreed; unversioned objects are gone.
  public static func removeObjects(
    _ uri: String, recursive: Bool = false, confirmed: Bool, region: String? = nil, profile: String? = nil,
    on machine: String? = nil
  ) async throws {
    _ = try transfer("s3.remove", HSRAWSTransferRequest(
      source: uri, recursive: recursive, region: region, profile: profile, confirmed: confirmed), on: machine)
  }

  /// Unblended cost from `start` up to `end` (`end` excluded), by month or
  /// day, split by service when `byService`: Cost Explorer's answer summed
  /// into numbers.
  public static func costSummary(
    from start: Date, to end: Date, granularity: AWSCostGranularity = .monthly, byService: Bool = true,
    profile: String? = nil, on machine: String? = nil
  ) async throws -> [HSRAWSCostPeriod] {
    let input = AWSCostRequest(start: start, end: end, granularity: granularity, byService: byService)
    // Cost Explorer answers only in us-east-1.
    let context = AWSContext(region: "us-east-1", profile: profile, machine: machine)
    let output = try await context.send("ce", "get-cost-and-usage", input, as: AWSCostResponse.self)
    return (output.resultsByTime ?? []).map(\.period)
  }

  private static func transfer(_ operation: String, _ request: HSRAWSTransferRequest, on machine: String?) throws -> String {
    let answer = try HSRRemoteCall.call(plugin: "aws", operation: operation, request: request, on: machine, as: HSRAWSCallAnswer.self)
    if let error = answer.error { throw error }
    return answer.output ?? ""
  }
}

/// How Cost Explorer splits a summary.
public enum AWSCostGranularity: String, Codable, Sendable {
  case daily = "DAILY"
  case monthly = "MONTHLY"
}

/// One AWS service, as discovery answers it.
public struct AWSServiceInfo: Codable, Sendable, Equatable {
  /// The Swift type: `EC2`.
  public var name: String
  /// The module to import: `HSRAWSEC2`.
  public var module: String
  /// The model's name: `ec2`.
  public var modelName: String
  /// The CLI command: `ec2`, `s3api`.
  public var cliName: String
  /// How many operations and waiters it has.
  public var toolCount: Int

  public init(name: String, module: String, modelName: String, cliName: String, toolCount: Int) {
    self.name = name
    self.module = module
    self.modelName = modelName
    self.cliName = cliName
    self.toolCount = toolCount
  }
}

/// One generated function, as discovery answers it.
public struct AWSOperationInfo: Codable, Sendable, Equatable {
  /// `EC2.stopInstances`.
  public var name: String
  /// The AWS operation or waiter: `StopInstances`.
  public var operation: String
  /// The declaration to call.
  public var header: String
  public var description: String
  public var isDestructive: Bool

  public init(name: String, operation: String, header: String, description: String, isDestructive: Bool) {
    self.name = name
    self.operation = operation
    self.header = header
    self.description = description
    self.isDestructive = isDestructive
  }
}
