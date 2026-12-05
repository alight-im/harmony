import KwiftDB

/// `harmony-preferences-save`.
enum PreferencesMutations {
  static let save = MutationFunction(name: HarmonyMutationName.preferencesSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(PreferencesSave.self, from: arguments)
    guard save.profile.count <= Check.maximumText else { throw FunctionFailure.refused("profile too long") }
    if let layout = save.navigationLayout {
      guard layout.order.count <= 64, layout.pins.count <= 2,
            Set(layout.order).count == layout.order.count, Set(layout.pins).count == layout.pins.count,
            Set(layout.pins).isSubset(of: layout.order),
            layout.order.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 64 }) else {
        throw FunctionFailure.refused("invalid navigation layout")
      }
    }
    if let avatar = save.avatar, !avatar.isEmpty {
      // One file of the caller's own: a single key segment under its files.
      guard !avatar.contains("/") else { throw FunctionFailure.refused("the picture's file id \(avatar) has a /") }
      do { _ = try FileKey.file(owner: owner, file: avatar) } catch {
        throw FunctionFailure.refused("the picture's file id \(avatar) is not a file store key: \(error)")
      }
    }
    let rows = HarmonyRows(run)
    if let avatar = save.avatar, !avatar.isEmpty,
       let state = try await rows.find(FileRecord.Key(owner: owner, file: avatar))?.previewState,
       state != .pending {
      throw FunctionFailure.refused("Upload the profile picture again before saving.")
    }
    // A save from an app built before personalities does not carry the
    // field; it must not silently reset a choice made on a newer app.
    let existing = try await rows.find(PreferencesRecord.Key(owner: owner))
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
      fallbackModel: save.fallbackModel?.v2,
      backgroundModel: save.backgroundModel?.v2,
      profile: save.profile,
      personality: save.personality ?? existing?.personality,
      updated: save.at,
      loginAffinity: save.loginAffinity,
      // Nil keeps the picture (an older app's save); empty removes it.
      avatar: save.avatar.map { $0.isEmpty ? nil : $0 } ?? existing?.avatar,
      autoSyncWorkspaces: save.autoSyncWorkspaces ?? existing?.autoSyncWorkspaces,
      navigationLayout: save.navigationLayout ?? existing?.navigationLayout,
      workPlace: save.workPlace ?? existing?.workPlace,
      subagentMounts: save.subagentMounts ?? existing?.subagentMounts,
      pinnedFolded: save.pinnedFolded ?? existing?.pinnedFolded
    )
    try await rows.save(record)
    return try Check.answer(record)
  }
}
