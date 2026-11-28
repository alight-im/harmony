// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An EC2 VPC.
public struct HSRAWSVPC: Codable, Sendable, Equatable {
  /// The VPC id.
  public var id: String
  /// Its `Name` tag.
  public var name: String?
  /// Its IPv4 CIDR block.
  public var cidrBlock: String?
  /// Its IPv6 CIDR blocks.
  public var ipv6CidrBlocks: [String]
  /// Whether it is the region's default VPC.
  public var isDefault: Bool
  /// `pending` or `available`.
  public var state: String?

  /// A VPC from its parts.
  public init(
    id: String, name: String? = nil, cidrBlock: String? = nil, ipv6CidrBlocks: [String],
    isDefault: Bool, state: String? = nil
  ) {
    self.id = id
    self.name = name
    self.cidrBlock = cidrBlock
    self.ipv6CidrBlocks = ipv6CidrBlocks
    self.isDefault = isDefault
    self.state = state
  }
}
