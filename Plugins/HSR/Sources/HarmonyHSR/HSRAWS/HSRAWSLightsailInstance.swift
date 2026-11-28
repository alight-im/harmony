// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A Lightsail instance.
public struct HSRAWSLightsailInstance: Codable, Sendable, Equatable {
  /// Its name.
  public var name: String
  /// Its state, such as `running`.
  public var state: String?
  /// Its blueprint.
  public var blueprintId: String?
  /// Its bundle (size).
  public var bundleId: String?
  /// Its public IPv4 address.
  public var publicIp: String?
  /// Its private IPv4 address.
  public var privateIp: String?
  /// Its IPv6 addresses.
  public var ipv6Addresses: [String]
  /// Its availability zone.
  public var availabilityZone: String?
  /// When it was created.
  public var createdAt: String?

  /// A LightsailInstance from its parts.
  public init(
    name: String, state: String? = nil, blueprintId: String? = nil, bundleId: String? = nil,
    publicIp: String? = nil, privateIp: String? = nil, ipv6Addresses: [String],
    availabilityZone: String? = nil, createdAt: String? = nil
  ) {
    self.name = name
    self.state = state
    self.blueprintId = blueprintId
    self.bundleId = bundleId
    self.publicIp = publicIp
    self.privateIp = privateIp
    self.ipv6Addresses = ipv6Addresses
    self.availabilityZone = availabilityZone
    self.createdAt = createdAt
  }
}
