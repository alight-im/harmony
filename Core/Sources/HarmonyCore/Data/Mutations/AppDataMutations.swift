import KwiftDB

/// `harmony-app-data-save` and `harmony-app-data-delete`.
enum AppDataMutations {
  static let save = MutationFunction(name: HarmonyMutationName.appDataSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(AppDataSave.self, from: arguments)
    try Check.id(save.app, "app")
    try Check.id(save.key, "key")
    guard save.value.count <= AppDataRecord.maximumValueBytes else {
      throw FunctionFailure.refused("app data value is too large")
    }
    let record = AppDataRecord(owner: owner, app: save.app, key: save.key, value: save.value, updated: save.at)
    try await HarmonyRows(run).save(record)
    return try Check.answer(record)
  }

  static let delete = MutationFunction(name: HarmonyMutationName.appDataDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(AppDataTarget.self, from: arguments)
    try Check.id(target.app, "app")
    try Check.id(target.key, "key")
    try await HarmonyRows(run).remove(AppDataRecord.Key(owner: owner, app: target.app, key: target.key))
    return .bool(true)
  }
}
