// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An EC2 instance, flattened from `describe-instances`.
public struct HSRAWSInstance: Codable, Sendable, Equatable {
  /// The instance id (`i-…`).
  public var id: String
  /// Its `Name` tag.
  public var name: String?
  /// `pending`, `running`, `stopping`, `stopped`, `shutting-down` or `terminated`.
  public var state: String
  /// Its instance type, such as `t4g.small`.
  public var type: String?
  /// The AMI it was launched from.
  public var imageId: String?
  /// When it launched (ISO 8601).
  public var launchTime: String?
  /// Its availability zone.
  public var availabilityZone: String?
  /// Its private IPv4 address.
  public var privateIp: String?
  /// Its public IPv4 address.
  public var publicIp: String?
  /// Its IPv6 addresses.
  public var ipv6Addresses: [String]
  /// Its VPC.
  public var vpcId: String?
  /// Its subnet.
  public var subnetId: String?
  /// Its key pair.
  public var keyName: String?
  /// Its security groups.
  public var securityGroupIds: [String]
  /// Its tags.
  public var tags: [String: String]

  /// A Instance from its parts.
  public init(
    id: String, name: String? = nil, state: String, type: String? = nil, imageId: String? = nil,
    launchTime: String? = nil, availabilityZone: String? = nil, privateIp: String? = nil,
    publicIp: String? = nil, ipv6Addresses: [String], vpcId: String? = nil, subnetId: String? =
    nil, keyName: String? = nil, securityGroupIds: [String], tags: [String: String]
  ) {
    self.id = id
    self.name = name
    self.state = state
    self.type = type
    self.imageId = imageId
    self.launchTime = launchTime
    self.availabilityZone = availabilityZone
    self.privateIp = privateIp
    self.publicIp = publicIp
    self.ipv6Addresses = ipv6Addresses
    self.vpcId = vpcId
    self.subnetId = subnetId
    self.keyName = keyName
    self.securityGroupIds = securityGroupIds
    self.tags = tags
  }
}
