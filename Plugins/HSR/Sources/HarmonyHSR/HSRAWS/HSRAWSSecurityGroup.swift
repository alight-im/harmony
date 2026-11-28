// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An EC2 security group with its rules.
public struct HSRAWSSecurityGroup: Codable, Sendable, Equatable {
  /// The group id (`sg-…`).
  public var id: String
  /// Its name.
  public var name: String
  /// Its description.
  public var description: String?
  /// Its VPC.
  public var vpcId: String?
  /// Its inbound rules.
  public var inbound: [HSRAWSPermission]
  /// Its outbound rules.
  public var outbound: [HSRAWSPermission]

  /// A SecurityGroup from its parts.
  public init(
    id: String, name: String, description: String? = nil, vpcId: String? = nil, inbound:
    [HSRAWSPermission], outbound: [HSRAWSPermission]
  ) {
    self.id = id
    self.name = name
    self.description = description
    self.vpcId = vpcId
    self.inbound = inbound
    self.outbound = outbound
  }
}
