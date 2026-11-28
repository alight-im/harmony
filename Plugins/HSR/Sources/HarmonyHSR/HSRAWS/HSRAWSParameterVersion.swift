// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// The version a parameter write made.
public struct HSRAWSParameterVersion: Codable, Sendable, Equatable {
  /// The new version.
  public var version: Int
  /// `Standard`, `Advanced` or `Intelligent-Tiering`.
  public var tier: String?

  /// A ParameterVersion from its parts.
  public init(version: Int, tier: String? = nil) {
    self.version = version
    self.tier = tier
  }
}
