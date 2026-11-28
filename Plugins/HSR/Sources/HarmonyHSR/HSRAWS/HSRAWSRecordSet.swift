// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A Route 53 record set.
public struct HSRAWSRecordSet: Codable, Sendable, Equatable {
  /// Its name, ending in a dot.
  public var name: String
  /// Its type, such as `A`, `AAAA` or `CNAME`.
  public var type: String
  /// Its TTL in seconds.
  public var ttl: Int?
  /// Its values.
  public var values: [String]
  /// The DNS name an alias record points to.
  public var aliasTarget: String?

  /// A RecordSet from its parts.
  public init(
    name: String, type: String, ttl: Int? = nil, values: [String], aliasTarget: String? = nil
  ) {
    self.name = name
    self.type = type
    self.ttl = ttl
    self.values = values
    self.aliasTarget = aliasTarget
  }
}
