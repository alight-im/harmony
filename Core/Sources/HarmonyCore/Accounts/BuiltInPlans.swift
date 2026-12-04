/// The plans every server has (docs/DATA.md, Accounts: built-in plans). A
/// `plans` row of the same id replaces one.
public enum BuiltInPlans {
  /// The plan an account with no row, or no known plan, is on.
  public static let defaultID = "free"

  /// Every built-in plan, cheapest first.
  public static let all: [PlanRecord] = {
    let free: [Entitlement] = [.memory, .artifacts, .voiceInput, .freeModels]
    let pro = free + [
      .webSearch, .fileAttachments, .imageInput, .imageGeneration, .cheapModels, .mediumModels, .highModels,
      .bot, .botBrowser,
    ]
    let max5x = pro + [.workMode]
    let max10x = max5x + [.machineTunnel, .cloudVM, .premiumModels, .customEndpoints]
    return [
      PlanRecord(
        plan: "free", name: "Free", fiveHour: 250_000, weekly: 1_000_000, entitlements: free.map(\.rawValue),
        storage: 0),
      plan("pro", "Pro", monthly: 19, pro, gigabytes: 20),
      plan("max5x", "Max 5x", monthly: 99, max5x, gigabytes: 100),
      plan("max10x", "Max 10x", monthly: 199, max10x, gigabytes: 200),
      // Not sold: the owner's own plan, to see real usage against a plan.
      plan("max20x", "Max 20x", monthly: 398, max10x, gigabytes: 400),
    ]
  }()

  /// The built-in plan `id`, or nil.
  public static func plan(_ id: String) -> PlanRecord? {
    all.first { $0.plan == id }
  }

  /// A week's spend for a subscription of `monthly` dollars: what is left
  /// after the App Store's 15%, less a 20% margin, spread over the weeks of
  /// a year, in micro-dollars.
  public static func weekly(monthly: Int64) -> Int64 {
    monthly * 1_000_000 * 85 / 100 * 80 / 100 * 12 / 52
  }

  /// A five-hour window: a quarter of the week, so the week cannot go in
  /// one sitting.
  public static func fiveHour(monthly: Int64) -> Int64 {
    weekly(monthly: monthly) / 4
  }

  private static func plan(
    _ id: String, _ name: String, monthly: Int64, _ entitlements: [Entitlement], gigabytes: Int64
  ) -> PlanRecord {
    PlanRecord(
      plan: id, name: name, fiveHour: fiveHour(monthly: monthly), weekly: weekly(monthly: monthly),
      entitlements: entitlements.map(\.rawValue), storage: gigabytes * 1_000_000_000)
  }
}
