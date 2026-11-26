import KwiftDB

/// `harmony-account-entitlement`, `-enforce` and `-plan`: the owner trying
/// its own account on the developer page (docs/DATA.md, Accounts).
enum AccountMutations {
  static let entitlement = MutationFunction(name: HarmonyMutationName.accountEntitlement.rawValue) { run, caller, arguments in
    let change = try Check.arguments(AccountEntitlementChange.self, from: arguments)
    guard let entitlement = Entitlement(name: change.entitlement) else {
      throw FunctionFailure.refused("unknown entitlement \(change.entitlement)")
    }
    let rows = HarmonyRows(run)
    var record = try await ownerAccount(rows, caller)
    record.grants.removeAll { $0 == entitlement.rawValue }
    record.revokes.removeAll { $0 == entitlement.rawValue }
    switch change.setting {
    case .plan: break
    case .on: record.grants.append(entitlement.rawValue)
    case .off: record.revokes.append(entitlement.rawValue)
    }
    try await rows.save(record)
    return .bool(true)
  }

  static let enforce = MutationFunction(name: HarmonyMutationName.accountEnforce.rawValue) { run, caller, arguments in
    let change = try Check.arguments(AccountEnforce.self, from: arguments)
    let rows = HarmonyRows(run)
    var record = try await ownerAccount(rows, caller)
    record.enforce = change.enforce
    try await rows.save(record)
    return .bool(true)
  }

  static let plan = MutationFunction(name: HarmonyMutationName.accountPlan.rawValue) { run, caller, arguments in
    let choice = try Check.arguments(AccountPlanChoice.self, from: arguments)
    let rows = HarmonyRows(run)
    var record = try await ownerAccount(rows, caller)
    let custom = try await rows.find(PlanRecord.Key(plan: choice.plan))
    guard custom != nil || BuiltInPlans.plan(choice.plan) != nil else {
      throw FunctionFailure.refused("unknown plan \(choice.plan)")
    }
    record.tier = choice.plan
    try await rows.save(record)
    return .bool(true)
  }

  /// The caller's row, when the caller is the server's owner; refused for
  /// anyone else.
  private static func ownerAccount(_ rows: HarmonyRows, _ caller: Caller) async throws -> AccountRecord {
    let owner = try caller.owner
    guard let record = try await rows.find(AccountRecord.Key(owner: owner)), record.serverOwner == true else {
      throw FunctionFailure.refused("only the server's owner can change this")
    }
    return record
  }
}
