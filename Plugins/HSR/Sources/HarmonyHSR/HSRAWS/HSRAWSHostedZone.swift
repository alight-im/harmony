// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A Route 53 hosted zone.
public struct HSRAWSHostedZone: Codable, Sendable, Equatable {
  /// The zone id, without `/hostedzone/`.
  public var id: String
  /// Its domain, ending in a dot.
  public var name: String
  /// Whether it is a private zone.
  public var isPrivate: Bool
  /// How many record sets it holds.
  public var recordCount: Int?

  /// A HostedZone from its parts.
  public init(id: String, name: String, isPrivate: Bool, recordCount: Int? = nil) {
    self.id = id
    self.name = name
    self.isPrivate = isPrivate
    self.recordCount = recordCount
  }
}
