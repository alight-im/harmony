// Part of the AWS App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRAWS` module's
// interface from it, and the App's plugin shares its types.

/// One period of a Cost Explorer summary.
public struct HSRAWSCostPeriod: Codable, Sendable, Equatable {
  /// The first day (YYYY-MM-DD).
  public var start: String
  /// The day after the last (YYYY-MM-DD).
  public var end: String
  /// The period's unblended cost (the groups' sum when grouped).
  public var total: Double
  /// The currency, such as `USD`.
  public var unit: String
  /// The cost by service, when grouped.
  public var groups: [HSRAWSCostGroup]
  /// Whether the period is still estimated.
  public var estimated: Bool

  /// A CostPeriod from its parts.
  public init(
    start: String, end: String, total: Double, unit: String, groups: [HSRAWSCostGroup],
    estimated: Bool
  ) {
    self.start = start
    self.end = end
    self.total = total
    self.unit = unit
    self.groups = groups
    self.estimated = estimated
  }
}
