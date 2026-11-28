// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One inbound or outbound rule of a security group.
public struct HSRAWSPermission: Codable, Sendable, Equatable {
  /// `tcp`, `udp`, `icmp`, `icmpv6` or `-1` for all.
  public var ipProtocol: String
  /// The first port.
  public var fromPort: Int?
  /// The last port.
  public var toPort: Int?
  /// IPv4 ranges it allows.
  public var cidrs: [String]
  /// IPv6 ranges it allows.
  public var ipv6Cidrs: [String]
  /// Security groups it allows.
  public var groupIds: [String]

  /// A Permission from its parts.
  public init(
    ipProtocol: String, fromPort: Int? = nil, toPort: Int? = nil, cidrs: [String], ipv6Cidrs:
    [String], groupIds: [String]
  ) {
    self.ipProtocol = ipProtocol
    self.fromPort = fromPort
    self.toPort = toPort
    self.cidrs = cidrs
    self.ipv6Cidrs = ipv6Cidrs
    self.groupIds = groupIds
  }
}
