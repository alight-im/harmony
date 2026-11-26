import HarmonyCore

/// Turns the V1 account, plan and default-model settings (kept in the owner's store) into V2 rows.
enum AccountMapper {
  private static let renamedTiers = ["tier1": "pro", "tier2": "max5x", "tier3": "max10x"]

  /// One `accounts` row per `account.<user>` setting, read as V1's `Accounts::load` reads it:
  /// legacy tier names renamed, entitlement names normalized, `boost` 100 when absent. `usage.<user>`
  /// and `spend.<user>` become the row's `usage` and `spend`; they are left unconsumed for an account that has no row.
  static func accounts(settings: LegacySettings, consumed: inout Set<String>) -> [AccountRecord] {
    settings.keys(withPrefix: "account.").compactMap { key in
      guard let account = settings[key] else { return nil }
      let user = String(key.dropFirst("account.".count))
      consumed.insert(key)
      let tier = account.text("tier", default: "free")
      let usage = settings["usage.\(user)"].map {
        AccountUsage(
          fiveHourStart: $0.int("five_hour_start"), fiveHourUsed: $0.int("five_hour_used"),
          weeklyStart: $0.int("weekly_start"), weeklyUsed: $0.int("weekly_used"))
      }
      let spend = settings["spend.\(user)"].map {
        AccountSpend(monthStart: $0.int("month_start"), monthUsed: $0.int("month_used"), total: $0.int("total"))
      }
      if usage != nil { consumed.insert("usage.\(user)") }
      if spend != nil { consumed.insert("spend.\(user)") }
      return AccountRecord(
        owner: user,
        tier: renamedTiers[tier] ?? tier,
        grants: LegacyEntitlement.names(account.field("grants")),
        revokes: LegacyEntitlement.names(account.field("revokes")),
        boost: account.int("boost", default: 100),
        created: account.int("created"),
        blocked: account.int("blocked") != 0,
        enforce: account.int("enforce") != 0,
        usage: usage,
        spend: spend
      )
    }
  }

  /// One `plans` row per `tier.<id>` setting that has a `name`; a setting without one resets the plan to the built-in one and is consumed without a row.
  static func plans(settings: LegacySettings, consumed: inout Set<String>) -> [PlanRecord] {
    settings.keys(withPrefix: "tier.").compactMap { key in
      guard let plan = settings[key] else { return nil }
      consumed.insert(key)
      guard plan.has("name") else { return nil }
      return PlanRecord(
        plan: String(key.dropFirst("tier.".count)),
        name: plan.text("name"),
        fiveHour: plan.int("five_hour"),
        weekly: plan.int("weekly"),
        entitlements: LegacyEntitlement.names(plan.field("entitlements")),
        storage: plan.has("storage") ? plan.int("storage") : nil
      )
    }
  }

  /// One `default_models` row per `default_model` (scope `default`) and `default_model.<scope>` setting.
  static func defaultModels(settings: LegacySettings, consumed: inout Set<String>) -> [DefaultModelRecord] {
    var records: [DefaultModelRecord] = []
    if let value = settings["default_model"] {
      consumed.insert("default_model")
      records.append(DefaultModelRecord(scope: "default", route: ModelRoute(provider: value.text("provider"), model: value.text("model"))))
    }
    for key in settings.keys(withPrefix: "default_model.") {
      guard let value = settings[key] else { continue }
      consumed.insert(key)
      records.append(
        DefaultModelRecord(
          scope: String(key.dropFirst("default_model.".count)),
          route: ModelRoute(provider: value.text("provider"), model: value.text("model"))))
    }
    return records
  }
}
