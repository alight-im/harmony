import KwiftDB

/// `harmony-preferences-save`.
enum PreferencesMutations {
  static let save = MutationFunction(name: HarmonyMutationName.preferencesSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(PreferencesSave.self, from: arguments)
    guard save.profile.count <= Check.maximumText else { throw FunctionFailure.refused("profile too long") }
    let record = PreferencesRecord(
      owner: owner,
      // Routes are kept in V2 spelling; one imported from V1 is rewritten
      // the first time the preferences are saved.
      homeModel: save.homeModel?.v2,
      homeThinking: save.homeThinking,
      favorites: save.favorites.map { favorite in
        var favorite = favorite
        favorite.route = favorite.route.v2
        return favorite
      },
      titleModel: save.titleModel?.v2,
      titleFallbackModel: save.titleFallbackModel?.v2,
      memoryModel: save.memoryModel?.v2,
      profile: save.profile,
      updated: save.at,
      loginAffinity: save.loginAffinity
    )
    try await HarmonyRows(run).save(record)
    return try Check.answer(record)
  }
}
