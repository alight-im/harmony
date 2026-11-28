// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An S3 bucket.
public struct HSRAWSBucket: Codable, Sendable, Equatable {
  /// The bucket name.
  public var name: String
  /// When it was created (ISO 8601).
  public var creationDate: String?

  /// A Bucket from its parts.
  public init(name: String, creationDate: String? = nil) {
    self.name = name
    self.creationDate = creationDate
  }
}
