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

/// Where and as whom AWS calls run: a region and a CLI profile (nil: the
/// profile's region, the default credential chain) on a machine of the
/// account (nil: where the script runs). Credentials never pass through
/// here: the AWS App's plugin runs `aws` with the computer's own.
public struct AWSContext: Sendable, Hashable {
  public var region: String?
  public var profile: String?
  public var machine: String?

  public init(region: String? = nil, profile: String? = nil, machine: String? = nil) {
    self.region = region
    self.profile = profile
    self.machine = machine
  }

  /// Runs the CLI operation `operation` of `service` with `input` (sent on
  /// standard input as `--cli-input-json`) and decodes its answer.
  /// `destructive` operations need `confirmed`; `download` is the
  /// Work-folder file a streamed output goes to, `upload` the file a
  /// streamed input comes from.
  ///
  /// - Throws: ``AWSError``.
  public func send<Input: Encodable, Output: Decodable>(
    _ service: String, _ operation: String, _ input: Input, as output: Output.Type, destructive: Bool = false,
    confirmed: Bool = false, download: String? = nil, upload: AWSUpload? = nil
  ) async throws -> Output {
    if destructive, !confirmed {
      throw AWSError(kind: .confirmationRequired, service: service, operation: operation,
        message: "\(operation) is destructive: ask the person, then pass confirmed: true.")
    }
    let request = HSRAWSCallRequest(
      service: service, operation: operation, input: try AWSCoding.json(input, service: service, operation: operation),
      region: region, profile: profile, confirmed: confirmed, download: download, upload: upload)
    let text = try perform(request)
    return try AWSCoding.decode(output, from: text, service: service, operation: operation)
  }

  /// Runs the CLI waiter `waiter` (`aws <service> wait <waiter>`) with
  /// `input`, for at most `timeoutSeconds`.
  ///
  /// - Throws: ``AWSError`` when the condition fails or never comes.
  public func wait<Input: Encodable>(_ service: String, _ waiter: String, _ input: Input, timeoutSeconds: Int) async throws {
    let request = HSRAWSCallRequest(
      service: service, operation: waiter, input: try AWSCoding.json(input, service: service, operation: waiter),
      region: region, profile: profile, waiter: true, timeoutSeconds: timeoutSeconds)
    _ = try perform(request)
  }

  /// Sends `request` to the AWS App's plugin and answers the CLI's output.
  func perform(_ request: HSRAWSCallRequest) throws -> String {
    let answer = try HSRRemoteCall.call(plugin: "aws", operation: "call", request: request, on: machine, as: HSRAWSCallAnswer.self)
    if let error = answer.error { throw error }
    return answer.output ?? ""
  }
}
