// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An EC2 subnet.
public struct HSRAWSSubnet: Codable, Sendable, Equatable {
  /// The subnet id.
  public var id: String
  /// Its `Name` tag.
  public var name: String?
  /// Its VPC.
  public var vpcId: String
  /// Its IPv4 CIDR block.
  public var cidrBlock: String?
  /// Its IPv6 CIDR blocks.
  public var ipv6CidrBlocks: [String]
  /// Its availability zone.
  public var availabilityZone: String?
  /// How many IPv4 addresses are free.
  public var availableIpAddressCount: Int?

  /// A Subnet from its parts.
  public init(
    id: String, name: String? = nil, vpcId: String, cidrBlock: String? = nil, ipv6CidrBlocks:
    [String], availabilityZone: String? = nil, availableIpAddressCount: Int? = nil
  ) {
    self.id = id
    self.name = name
    self.vpcId = vpcId
    self.cidrBlock = cidrBlock
    self.ipv6CidrBlocks = ipv6CidrBlocks
    self.availabilityZone = availabilityZone
    self.availableIpAddressCount = availableIpAddressCount
  }
}
