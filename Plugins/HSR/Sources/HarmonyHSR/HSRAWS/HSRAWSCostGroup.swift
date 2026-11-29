// Part of the AWS App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRAWS` module's
// interface from it, and the App's plugin shares its types.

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
