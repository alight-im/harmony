// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A CloudWatch Logs group.
public struct HSRAWSLogGroup: Codable, Sendable, Equatable {
  /// The group name, such as `/aws/lambda/api`.
  public var name: String
  /// When it was created, in milliseconds since 1970.
  public var creationTime: Int?
  /// How many bytes it stores.
  public var storedBytes: Int?
  /// How long events are kept; nil keeps them forever.
  public var retentionInDays: Int?

  /// A LogGroup from its parts.
  public init(
    name: String, creationTime: Int? = nil, storedBytes: Int? = nil, retentionInDays: Int? = nil
  ) {
    self.name = name
    self.creationTime = creationTime
    self.storedBytes = storedBytes
    self.retentionInDays = retentionInDays
  }
}
