// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A DNS record of a ACS zone.
public struct HSRACSRecord: Codable, Sendable, Equatable {
  /// The record id.
  public var id: String
  /// Its zone id.
  public var zone: String
  /// Its name.
  public var name: String
  /// `A`, `AAAA`, `CNAME`, `TXT`, `MX`, `NS`, `SRV` or `PTR`.
  public var type: String
  /// Its TTL in seconds.
  public var ttl: Int?
  /// Its value; an `A` value `instance:<id>` answers that guest's address while it runs.
  public var value: String
  /// The MX or SRV priority.
  public var aux: Int?
  /// The region it answers for, when it is per region.
  public var region: String?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Record from its parts.
  public init(
    id: String, zone: String, name: String, type: String, ttl: Int? = nil, value: String, aux:
    Int? = nil, region: String? = nil, createdAt: String? = nil
  ) {
    self.id = id
    self.zone = zone
    self.name = name
    self.type = type
    self.ttl = ttl
    self.value = value
    self.aux = aux
    self.region = region
    self.createdAt = createdAt
  }
}
