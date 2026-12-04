import KwiftDB

/// The `bot` check the Chat Bot's mutations share: the Bot comes with paid
/// plans (docs/DATA.md, Accounts: Entitlements).
public enum BotAccess {
  /// Whether `owner`'s plan includes `entitlement`.
  public static func allows(_ entitlement: Entitlement = .bot, owner: String, rows: HarmonyRows) async throws -> Bool {
    let account = try await rows.find(AccountRecord.Key(owner: owner))
    let plans = try await rows.all(PlanRecord.self, where: [])
    return AccountStanding(account: account, custom: plans).allows(entitlement)
  }

  /// Throws the plan's refusal unless `owner` may use the Chat Bot.
  public static func check(owner: String, rows: HarmonyRows) async throws {
    guard try await allows(owner: owner, rows: rows) else {
      throw FunctionFailure.refused("Your plan doesn't include the Bot. It comes with paid plans.")
    }
  }
}
