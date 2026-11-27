import KwiftDB

/// `harmony-plugin-hook-save` and `harmony-plugin-hook-delete`
/// (docs/PLUGIN_ARCHITECTURE.md, Hooks).
enum PluginHookMutations {
  /// The most hooks one App has.
  static let maximumHooks = 50

  static let save = MutationFunction(name: HarmonyMutationName.pluginHookSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(PluginHookSave.self, from: arguments)
    try Check.id(save.app, "App")
    try Check.id(save.hook, "hook")
    guard !save.operation.isEmpty, save.operation.count <= 128 else { throw FunctionFailure.refused("invalid operation") }
    if let page = save.page { try Check.id(page, "page") }
    let rows = HarmonyRows(run)
    let key = PluginHookRecord.Key(owner: owner, app: save.app, hook: save.hook)
    let existing = try await rows.find(key)
    if existing == nil {
      let count = try await rows.all(PluginHookRecord.self, where: [.equals("owner", owner), .equals("app", save.app)]).count
      guard count < maximumHooks else { throw FunctionFailure.refused("an App has at most \(maximumHooks) hooks") }
    }
    let record = PluginHookRecord(
      owner: owner, app: save.app, hook: save.hook, event: save.event, operation: save.operation, page: save.page,
      created: existing?.created ?? save.at, updated: save.at)
    try await rows.save(record)
    return try Check.answer(record)
  }

  static let delete = MutationFunction(name: HarmonyMutationName.pluginHookDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(PluginHookTarget.self, from: arguments)
    guard let hook = target.hook else { throw FunctionFailure.refused("invalid hook id") }
    try await HarmonyRows(run).remove(PluginHookRecord.Key(owner: owner, app: target.app, hook: hook))
    return .bool(true)
  }
}
