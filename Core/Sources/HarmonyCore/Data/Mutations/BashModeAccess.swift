import KwiftDB

/// The `host_machine` check bash-mode mutations share (docs/BASH_MODE.md).
enum BashModeAccess {
  /// Throws the plan's refusal unless `owner` may use the server machine.
  static func check(owner: String, rows: HarmonyRows) async throws {
    let account = try await rows.find(AccountRecord.Key(owner: owner))
    let plans = try await rows.all(PlanRecord.self, where: [])
    guard AccountStanding(account: account, custom: plans).allows(.hostMachine) else {
      throw FunctionFailure.refused("Your plan doesn't include server machine.")
    }
  }
}
