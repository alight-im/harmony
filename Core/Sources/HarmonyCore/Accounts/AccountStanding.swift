/// Where an account stands: its plan, what it may use and how much of its
/// plan's windows it has spent (docs/DATA.md, Accounts; `harmony-account`).
public struct AccountStanding: Codable, Sendable, Equatable {
  /// A plan the owner can switch to.
  public struct PlanChoice: Codable, Sendable, Equatable, Identifiable {
    public var plan: String
    public var name: String
    public var id: String { plan }

    public init(plan: String, name: String) {
      self.plan = plan
      self.name = name
    }
  }

  public static let fiveHours: Int64 = 5 * 60 * 60 * 1000
  public static let week: Int64 = 7 * 24 * 60 * 60 * 1000

  public var plan: String
  public var planName: String
  /// The entitlements in effect, by full name.
  public var entitlements: [String]
  public var grants: [String]
  public var revokes: [String]
  public var enforce: Bool
  public var boost: Int64
  public var isOwner: Bool
  public var fiveHour: AccountWindow
  public var weekly: AccountWindow
  /// Spend at list prices; for the owner only.
  public var spend: AccountSpend?
  /// The plans the owner can choose; empty for anyone else.
  public var plans: [PlanChoice]
  /// The account's id, as the server knows the caller; nil where a
  /// standing is worked out without a caller.
  public var owner: String?

  /// Whether `entitlement` is in effect.
  public func allows(_ entitlement: Entitlement) -> Bool {
    entitlements.contains(entitlement.rawValue)
  }

  /// Whether limits apply: everyone but the owner, and the owner with
  /// `enforce`.
  public var limited: Bool { !isOwner || enforce }

  /// How `account` stands, with `custom` the server's `plans` rows. An
  /// account with no row is on the default plan.
  public init(account: AccountRecord?, custom: [PlanRecord]) {
    let isOwner = account?.serverOwner == true
    let tier = account?.tier ?? BuiltInPlans.defaultID
    let plan = Self.plan(tier, custom: custom)
    let grants = account?.grants ?? []
    let revokes = account?.revokes ?? []
    let boost = account?.boost ?? 100
    // The plan's (every one for the owner), plus grants, minus revokes.
    let base = isOwner ? Entitlement.allCases.map(\.rawValue) : plan.entitlements
    var granted = base.filter { !revokes.contains($0) }
    for name in grants where !granted.contains(name) && !revokes.contains(name) { granted.append(name) }
    let usage = account?.usage ?? AccountUsage()
    self.plan = plan.plan
    planName = plan.name
    entitlements = granted
    self.grants = grants
    self.revokes = revokes
    enforce = account?.enforce ?? false
    self.boost = boost
    self.isOwner = isOwner
    fiveHour = AccountWindow(
      limit: Self.boosted(plan.fiveHour, boost), used: usage.fiveHourUsed, start: usage.fiveHourStart,
      length: Self.fiveHours)
    weekly = AccountWindow(
      limit: Self.boosted(plan.weekly, boost), used: usage.weeklyUsed, start: usage.weeklyStart,
      length: Self.week)
    spend = isOwner ? account?.spend : nil
    plans = isOwner ? Self.choices(custom: custom) : []
  }

  /// The plan `id`: a `plans` row, else the built-in one, else the default.
  public static func plan(_ id: String, custom: [PlanRecord]) -> PlanRecord {
    if let row = custom.first(where: { $0.plan == id }) {
      var row = row
      if row.storage == nil { row.storage = BuiltInPlans.plan(id)?.storage }
      return row
    }
    return BuiltInPlans.plan(id) ?? BuiltInPlans.all[0]
  }

  private static func choices(custom: [PlanRecord]) -> [PlanChoice] {
    var choices = BuiltInPlans.all.map { PlanChoice(plan: $0.plan, name: $0.name) }
    for row in custom {
      if let index = choices.firstIndex(where: { $0.plan == row.plan }) {
        choices[index].name = row.name
      } else {
        choices.append(PlanChoice(plan: row.plan, name: row.name))
      }
    }
    return choices
  }

  /// `limit` times `boost` percent; no limit stays no limit.
  private static func boosted(_ limit: Int64, _ boost: Int64) -> Int64 {
    limit < 0 ? limit : limit * boost / 100
  }
}
