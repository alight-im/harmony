// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An S3 object from `list-objects-v2`.
public struct HSRAWSObject: Codable, Sendable, Equatable {
  /// The object key.
  public var key: String
  /// Its size in bytes.
  public var size: Int
  /// When it last changed (ISO 8601).
  public var lastModified: String?
  /// Its ETag.
  public var eTag: String?
  /// Its storage class.
  public var storageClass: String?

  /// A Object from its parts.
  public init(
    key: String, size: Int, lastModified: String? = nil, eTag: String? = nil, storageClass:
    String? = nil
  ) {
    self.key = key
    self.size = size
    self.lastModified = lastModified
    self.eTag = eTag
    self.storageClass = storageClass
  }
}
