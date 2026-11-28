// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A control plane's health and the configuration it advertises (`acs status`).
public struct HSRACSStatus: Codable, Sendable, Equatable {
  /// Whether `GET health` answered 200.
  public var healthy: Bool
  /// `GET v1/system/config` as pretty JSON: the sync port and other advertised settings.
  public var configuration: String

  /// A Status from its parts.
  public init(healthy: Bool, configuration: String) {
    self.healthy = healthy
    self.configuration = configuration
  }
}
