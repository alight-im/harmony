// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One content-addressed version of a vault file.
public struct HSRACSFileVersion: Codable, Sendable, Equatable {
  /// The version number.
  public var version: Int
  /// The content's SHA-256.
  public var contentSHA256: String?
  /// Its size in bytes.
  public var size: Int?
  /// When it was written (ISO 8601).
  public var at: String?
  /// The principal that wrote it.
  public var by: String?

  /// A FileVersion from its parts.
  public init(
    version: Int, contentSHA256: String? = nil, size: Int? = nil, at: String? = nil, by: String?
    = nil
  ) {
    self.version = version
    self.contentSHA256 = contentSHA256
    self.size = size
    self.at = at
    self.by = by
  }
}
