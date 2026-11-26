import HarmonyCore

/// Builds the account's `preferences` row from the V1 settings.
enum PreferencesMapper {
  /// What was left out of the row.
  struct Result {
    var record: PreferencesRecord?
    /// Favorites whose key has no `:` between provider and model.
    var malformedFavorites: [String] = []
    /// `favorite.<key>` presets whose key is not in the `favorites` list.
    var strayPresets: [String] = []
  }

  /// Maps `preferences` (to `profile`), `route.chat.home` (to `homeModel`), `reasoning.chat.home`
  /// (to `homeThinking`), `favorites` and `favorite.<key>`. The row exists only when one of the
  /// first four settings or one of the personal space's routes does. `route.title.<local>`,
  /// `route.fallback.<local>` and `route.memory.<local>` become `titleModel`, `titleFallbackModel` and
  /// `memoryModel`; the other projects' routes are left unconsumed.
  static func map(owner: String, settings: LegacySettings, local: String?, consumed: inout Set<String>) -> Result {
    let routeKeys = local.map { local in ["title", "fallback", "memory"].map { "route.\($0).\(local)" } } ?? []
    let keys = ["preferences", "route.chat.home", "reasoning.chat.home", "favorites"] + routeKeys
    var result = Result()
    var listed: Set<String> = []
    var favorites: [FavoriteModel] = []
    if let list = settings["favorites"] {
      for item in list.items {
        let key = item.textValue
        listed.insert(key)
        let parts = key.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        if parts.count < 2 { result.malformedFavorites.append(key) }
        let route = ModelRoute(provider: parts.count < 2 ? "" : parts[0], model: parts.count < 2 ? key : parts[1])
        let preset = settings["favorite.\(key)"]
        let thinking = preset?.text("thinkingVariant") ?? ""
        let subtitle = preset?.text("subtitle") ?? ""
        favorites.append(
          FavoriteModel(route: route, thinking: thinking.isEmpty ? nil : thinking, subtitle: subtitle.isEmpty ? nil : subtitle))
      }
    }
    for key in settings.keys(withPrefix: "favorite.") {
      if listed.contains(String(key.dropFirst("favorite.".count))) {
        consumed.insert(key)
      } else {
        result.strayPresets.append(key)
      }
    }
    guard keys.contains(where: { settings[$0] != nil }) else { return result }
    consumed.formUnion(keys.filter { settings[$0] != nil })
    let thinking = settings["reasoning.chat.home"]?.text("level") ?? ""
    result.record = PreferencesRecord(
      owner: owner,
      homeModel: LegacyRoute.route(settings["route.chat.home"]),
      homeThinking: thinking.isEmpty ? nil : thinking,
      favorites: favorites,
      titleModel: routeKeys.first.flatMap { LegacyRoute.route(settings[$0]) },
      titleFallbackModel: routeKeys.dropFirst().first.flatMap { LegacyRoute.route(settings[$0]) },
      memoryModel: routeKeys.last.flatMap { LegacyRoute.route(settings[$0]) },
      profile: settings["preferences"]?.text("content") ?? "",
      updated: settings["preferences"]?.int("updated") ?? 0
    )
    return result
  }
}
