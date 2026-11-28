// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One version of a secret; its sealed value is never part of it.
public struct HSRTCSSecretVersion: Codable, Sendable, Equatable {
  /// The version number.
  public var version: Int
  /// When it was written (ISO 8601).
  public var at: String?

  /// A SecretVersion from its parts.
  public init(version: Int, at: String? = nil) {
    self.version = version
    self.at = at
  }
}
