/// One row of the `plans` table: a plan the server's operator defined or
/// changed. A plan with no row is the built-in plan of that id.
public struct PlanRecord: Codable, Sendable, Equatable, Identifiable {
  /// The plan id.
  public var plan: String
  public var name: String
  /// Spend allowed in a five-hour window, in micro-dollars; negative means unlimited.
  public var fiveHour: Int64
  /// Spend allowed in a week, in micro-dollars; negative means unlimited.
  public var weekly: Int64
  /// The entitlements the plan includes, by full name.
  public var entitlements: [String]
  /// Storage in bytes; negative means unlimited; nil means the built-in plan's.
  public var storage: Int64?

  public var id: String { plan }

  public init(plan: String, name: String, fiveHour: Int64, weekly: Int64, entitlements: [String], storage: Int64? = nil) {
    self.plan = plan
    self.name = name
    self.fiveHour = fiveHour
    self.weekly = weekly
    self.entitlements = entitlements
    self.storage = storage
  }
}
