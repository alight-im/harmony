// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One immutable, numbered version of a worker function.
public struct HSRTCSFunctionVersion: Codable, Sendable, Equatable {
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
