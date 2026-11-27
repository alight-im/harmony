import KwiftDB

/// `harmony-app-add`, `-enable`, `-current` and `-remove`: the person's
/// changes to the account's Apps (PLUGIN_ARCHITECTURE.md, Every device has
/// every App).
enum AppMutations {
  /// The HSR App, which cannot be disabled or removed (PLUGIN_ARCHITECTURE.md,
  /// Harmony's Apps).
  static let alwaysEnabled = "hsr"

  /// Adds a catalog App to the account at the catalog's version, enabled.
  static let add = MutationFunction(name: HarmonyMutationName.appAdd.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let change = try Check.arguments(AppChange.self, from: arguments)
    let rows = HarmonyRows(run)
    guard let offered = try await rows.find(AppCatalogRecord.Key(app: change.app)) else {
      throw FunctionFailure.refused("no App \(change.app) in the catalog")
    }
    try await rows.save(AppVersionRecord(
      owner: owner, app: offered.app, version: offered.version, file: offered.file, size: offered.size,
      sha256: offered.sha256, details: offered.details, uploaded: change.at))
    let existing = try await rows.find(AppRecord.Key(owner: owner, app: offered.app))
    try await rows.save(AppRecord(
      owner: owner, app: offered.app, name: offered.details.name, enabled: true, current: offered.version,
      builtIn: existing?.builtIn ?? false, updated: change.at))
    return .bool(true)
  }

  static let enable = MutationFunction(name: HarmonyMutationName.appEnable.rawValue) { run, caller, arguments in
    let change = try Check.arguments(AppChange.self, from: arguments)
    guard let enabled = change.enabled else { throw FunctionFailure.refused("enabled is required") }
    let rows = HarmonyRows(run)
    var record = try await installed(change.app, rows, caller)
    guard enabled || record.app != alwaysEnabled else {
      throw FunctionFailure.refused("\(record.name) is always enabled")
    }
    record.enabled = enabled
    record.updated = change.at
    try await rows.save(record)
    return .bool(true)
  }

  static let current = MutationFunction(name: HarmonyMutationName.appCurrent.rawValue) { run, caller, arguments in
    let change = try Check.arguments(AppChange.self, from: arguments)
    guard let version = change.version else { throw FunctionFailure.refused("version is required") }
    let rows = HarmonyRows(run)
    var record = try await installed(change.app, rows, caller)
    guard try await rows.find(AppVersionRecord.Key(owner: record.owner, app: change.app, version: version)) != nil else {
      throw FunctionFailure.refused("version \(version) of \(change.app) is not kept")
    }
    record.current = version
    record.updated = change.at
    try await rows.save(record)
    return .bool(true)
  }

  /// Removes an App and its versions from the account; a built-in App
  /// cannot be removed, only disabled.
  static let remove = MutationFunction(name: HarmonyMutationName.appRemove.rawValue) { run, caller, arguments in
    let change = try Check.arguments(AppChange.self, from: arguments)
    let rows = HarmonyRows(run)
    let record = try await installed(change.app, rows, caller)
    guard !record.builtIn else { throw FunctionFailure.refused("\(record.name) is built in; disable it instead") }
    for version in try await rows.all(AppVersionRecord.self, where: [
      .equals("owner", record.owner), .equals("app", record.app),
    ]) {
      try await rows.remove(version.key)
    }
    // Its hooks, timers and runs not sent yet go with it
    // (PLUGIN_ARCHITECTURE.md, Delivery).
    let owned: [Condition] = [.equals("owner", record.owner), .equals("app", record.app)]
    for hook in try await rows.all(PluginHookRecord.self, where: owned) { try await rows.remove(hook.key) }
    for timer in try await rows.all(TimerRecord.self, where: [
      .equals("owner", record.owner), .equals("createdBy", record.app),
    ]) {
      try await rows.remove(timer.key)
    }
    for run in try await rows.all(ScheduledRunRecord.self, where: owned + [.equals("state", ScheduledRunRecord.State.queued)]) {
      try await rows.remove(run.key)
    }
    try await rows.remove(record.key)
    return .bool(true)
  }

  private static func installed(_ app: String, _ rows: HarmonyRows, _ caller: Caller) async throws -> AppRecord {
    let owner = try caller.owner
    guard let record = try await rows.find(AppRecord.Key(owner: owner, app: app)) else {
      throw FunctionFailure.refused("the account has no App \(app)")
    }
    return record
  }
}
