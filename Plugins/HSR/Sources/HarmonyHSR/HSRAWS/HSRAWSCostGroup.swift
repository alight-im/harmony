// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One group of a Cost Explorer period, such as one service.
public struct HSRAWSCostGroup: Codable, Sendable, Equatable {
  /// The group's key, such as `Amazon Elastic Compute Cloud - Compute`.
  public var key: String
  /// Its unblended cost.
  public var amount: Double

  /// A CostGroup from its parts.
  public init(key: String, amount: Double) {
    self.key = key
    self.amount = amount
  }
}
