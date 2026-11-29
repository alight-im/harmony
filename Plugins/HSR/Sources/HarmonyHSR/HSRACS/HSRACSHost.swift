// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A compute host: a machine running the ACS host agent that ACS places guests, clusters and workers
/// on.
public struct HSRACSHost: Codable, Sendable, Equatable {
  /// The host id.
  public var id: String
  /// Its name.
  public var name: String
  /// The address it registered with.
  public var address: String?
  /// Its region.
  public var region: String?
  /// Its availability zone.
  public var zone: String?
  /// Its total capacity.
  public var capacity: HSRACSCapacity?
  /// Its last heartbeat (ISO 8601); a host without a recent one is not live.
  public var lastHeartbeat: String?
  /// Whether it is being drained of guests.
  public var draining: Bool?
  /// When it registered (ISO 8601).
  public var createdAt: String?

  /// A Host from its parts.
  public init(
    id: String, name: String, address: String? = nil, region: String? = nil, zone: String? =
    nil, capacity: HSRACSCapacity? = nil, lastHeartbeat: String? = nil, draining: Bool? = nil,
    createdAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.address = address
    self.region = region
    self.zone = zone
    self.capacity = capacity
    self.lastHeartbeat = lastHeartbeat
    self.draining = draining
    self.createdAt = createdAt
  }
}
