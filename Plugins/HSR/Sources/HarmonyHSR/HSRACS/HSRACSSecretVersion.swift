// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// One version of a secret; its sealed value is never part of it.
public struct HSRACSSecretVersion: Codable, Sendable, Equatable {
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
