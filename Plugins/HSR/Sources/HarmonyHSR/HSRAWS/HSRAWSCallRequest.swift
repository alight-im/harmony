// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One CLI call the script asks the AWS App's plugin for: `aws <service>
/// <operation> --cli-input-json` with `input` on standard input, or `aws
/// <service> wait <operation>` when `waiter`.
public struct HSRAWSCallRequest: Codable, Sendable, Equatable {
  public var service: String
  public var operation: String
  /// The operation's input as JSON, in AWS's member names.
  public var input: String
  public var region: String?
  public var profile: String?
  /// The person agreed to a destructive operation.
  public var confirmed: Bool
  public var waiter: Bool
  /// The Work-folder file a streamed output is written to.
  public var download: String?
  /// The Work-folder file a streamed input is read from.
  public var upload: AWSUpload?
  /// How long a waiter may poll.
  public var timeoutSeconds: Int?

  public init(
    service: String, operation: String, input: String, region: String? = nil, profile: String? = nil,
    confirmed: Bool = false, waiter: Bool = false, download: String? = nil, upload: AWSUpload? = nil,
    timeoutSeconds: Int? = nil
  ) {
    self.service = service
    self.operation = operation
    self.input = input
    self.region = region
    self.profile = profile
    self.confirmed = confirmed
    self.waiter = waiter
    self.download = download
    self.upload = upload
    self.timeoutSeconds = timeoutSeconds
  }
}

/// The plugin's answer: the CLI's JSON output, or the failure as an ``AWSError``.
public struct HSRAWSCallAnswer: Codable, Sendable, Equatable {
  public var output: String?
  public var error: AWSError?

  public init(output: String? = nil, error: AWSError? = nil) {
    self.output = output
    self.error = error
  }
}

/// One of the high-level transfers the plugin runs with `aws s3`, which
/// the service models do not describe: copies (multipart as needed),
/// presigned links and recursive removal.
public struct HSRAWSTransferRequest: Codable, Sendable, Equatable {
  public var source: String?
  public var destination: String?
  public var recursive: Bool
  public var expiresIn: Int?
  public var region: String?
  public var profile: String?
  public var confirmed: Bool

  public init(
    source: String? = nil, destination: String? = nil, recursive: Bool = false, expiresIn: Int? = nil,
    region: String? = nil, profile: String? = nil, confirmed: Bool = false
  ) {
    self.source = source
    self.destination = destination
    self.recursive = recursive
    self.expiresIn = expiresIn
    self.region = region
    self.profile = profile
    self.confirmed = confirmed
  }
}
