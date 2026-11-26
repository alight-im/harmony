/// Spend inside the two rolling limit windows, in micro-dollars (millionths of a dollar).
public struct AccountUsage: Codable, Sendable, Equatable {
  /// When the five-hour window began, or 0 when none is open.
  public var fiveHourStart: Int64
  public var fiveHourUsed: Int64
  /// When the weekly window began, or 0 when none is open.
  public var weeklyStart: Int64
  public var weeklyUsed: Int64

  public init(fiveHourStart: Int64 = 0, fiveHourUsed: Int64 = 0, weeklyStart: Int64 = 0, weeklyUsed: Int64 = 0) {
    self.fiveHourStart = fiveHourStart
    self.fiveHourUsed = fiveHourUsed
    self.weeklyStart = weeklyStart
    self.weeklyUsed = weeklyUsed
  }
}

/// Spend totals, in micro-dollars.
public struct AccountSpend: Codable, Sendable, Equatable {
  /// When the calendar month being counted began.
  public var monthStart: Int64
  public var monthUsed: Int64
  /// Everything ever spent.
  public var total: Int64

  public init(monthStart: Int64 = 0, monthUsed: Int64 = 0, total: Int64 = 0) {
    self.monthStart = monthStart
    self.monthUsed = monthUsed
    self.total = total
  }
}

/// One row of the `accounts` table: an account's plan, entitlement overrides and spend.
public struct AccountRecord: Codable, Sendable, Equatable {
  /// The account the row is about (its own owner).
  public var owner: String
  /// The plan id: `free`, `pro`, `max5x`, `max10x`, `max20x`, `owner`, or a custom plan (`plans`).
  public var tier: String
  /// Entitlements given on top of the plan, by full name (`com.harmony.ai.web_search`).
  public var grants: [String]
  /// Entitlements taken away from the plan.
  public var revokes: [String]
  /// Percent of the plan's limits the account gets; 100 is the plan as is.
  public var boost: Int64
  public var created: Int64
  /// True when the account may not use the assistant.
  public var blocked: Bool
  /// True when limits apply to an account that is exempt by default (the owner).
  public var enforce: Bool
  public var usage: AccountUsage?
  public var spend: AccountSpend?
  /// True for the server's owner (`HARMONY_OWNER`); nil otherwise.
  public var serverOwner: Bool?

  public init(
    owner: String,
    tier: String,
    grants: [String] = [],
    revokes: [String] = [],
    boost: Int64 = 100,
    created: Int64,
    blocked: Bool = false,
    enforce: Bool = false,
    usage: AccountUsage? = nil,
    spend: AccountSpend? = nil,
    serverOwner: Bool? = nil
  ) {
    self.serverOwner = serverOwner
    self.owner = owner
    self.tier = tier
    self.grants = grants
    self.revokes = revokes
    self.boost = boost
    self.created = created
    self.blocked = blocked
    self.enforce = enforce
    self.usage = usage
    self.spend = spend
  }
}
