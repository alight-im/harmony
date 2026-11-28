// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One AWS failure: what AWS (or the CLI, before calling it) said, with
/// AWS's error code (`InvalidInstanceID.NotFound`) when there is one.
public struct AWSError: Error, Codable, Sendable, Equatable, LocalizedError {
  public enum Kind: String, Codable, Sendable {
    /// AWS answered the call with an error; `code` is AWS's.
    case service
    /// The CLI refused the input before calling AWS (a missing or mistyped parameter).
    case invalidInput
    /// No usable credentials: none configured, or an SSO session expired.
    case credentials
    /// A destructive operation was called without `confirmed: true`.
    case confirmationRequired
    /// A waiter's condition failed or never came.
    case waiterFailed
    /// The CLI answered something the API could not read.
    case unexpectedOutput
    /// Any other failure of the CLI.
    case cli
  }

  public var kind: Kind
  public var code: String?
  /// The CLI command (`ec2`, `s3api`).
  public var service: String
  /// The CLI operation or waiter (`describe-instances`).
  public var operation: String
  public var message: String

  public init(kind: Kind, code: String? = nil, service: String, operation: String, message: String) {
    self.kind = kind
    self.code = code
    self.service = service
    self.operation = operation
    self.message = message
  }

  public var errorDescription: String? {
    "aws \(service) \(operation): " + (code.map { "\($0): " } ?? "") + message
  }

  /// A union value with a member this model does not know cannot be sent back.
  public static func unknownUnionMember(_ name: String) -> AWSError {
    AWSError(kind: .invalidInput, service: "", operation: "", message: "The union member \(name) is unknown to this model and cannot be sent.")
  }
}
