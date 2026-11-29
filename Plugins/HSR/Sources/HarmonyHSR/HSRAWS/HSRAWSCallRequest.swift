// Part of the AWS App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRAWS` module's
// interface from it, and the App's plugin shares its types.

/// One CLI call by its CLI names, which `HSRAWS.call` asks the AWS App's
/// plugin for: `aws <service> <operation> --cli-input-json`, with `input`
/// on standard input.
public struct HSRAWSCallRequest: Codable, Sendable, Equatable {
  /// The CLI command: `ec2`, `s3api`.
  public var service: String
  /// The CLI operation: `describe-instances`.
  public var operation: String
  /// The input as JSON, in AWS's member names.
  public var input: String
  /// The region; nil for the profile's.
  public var region: String?
  /// The CLI profile; nil for the default credential chain.
  public var profile: String?
  /// Whether the person agreed to a destructive operation.
  public var confirmed: Bool

  public init(
    service: String, operation: String, input: String = "{}", region: String? = nil, profile: String? = nil,
    confirmed: Bool = false
  ) {
    self.service = service
    self.operation = operation
    self.input = input
    self.region = region
    self.profile = profile
    self.confirmed = confirmed
  }
}

/// One `aws s3` transfer: copy, presign or remove.
public struct HSRAWSTransferRequest: Codable, Sendable, Equatable {
  /// An `s3://` URI or a Work-folder path.
  public var source: String?
  /// An `s3://` URI or a Work-folder path, for a copy.
  public var destination: String?
  /// Everything under a prefix.
  public var recursive: Bool
  /// How long a presigned URL is valid, in seconds.
  public var expiresIn: Int?
  public var region: String?
  public var profile: String?
  /// Whether the person agreed to a removal.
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
