// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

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
