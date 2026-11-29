// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// An authoritative DNS zone the ACS DNS server serves.
public struct HSRACSZone: Codable, Sendable, Equatable {
  /// The zone id.
  public var id: String
  /// The zone's domain.
  public var name: String
  /// Its project.
  public var project: String?
  /// Its serial, bumped on every change.
  public var serial: Int?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Zone from its parts.
  public init(
    id: String, name: String, project: String? = nil, serial: Int? = nil, createdAt: String? =
    nil
  ) {
    self.id = id
    self.name = name
    self.project = project
    self.serial = serial
    self.createdAt = createdAt
  }
}
