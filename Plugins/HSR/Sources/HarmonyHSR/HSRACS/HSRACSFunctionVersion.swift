// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// One immutable, numbered version of a worker function.
public struct HSRACSFunctionVersion: Codable, Sendable, Equatable {
  /// The version number.
  public var version: Int
  /// When it was published (ISO 8601).
  public var at: String?

  /// A FunctionVersion from its parts.
  public init(version: Int, at: String? = nil) {
    self.version = version
    self.at = at
  }
}
