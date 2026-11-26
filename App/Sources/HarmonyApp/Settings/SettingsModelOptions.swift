import Foundation
import HarmonyCore

/// One model a settings picker offers.
struct SettingsModelOption: Equatable, Identifiable {
  let route: ModelRoute
  let label: String
  /// The picker's tag for the route.
  var id: String { SettingsModelOptions.key(route) }
}

/// The models of one provider, under the provider's name.
struct SettingsModelGroup: Equatable, Identifiable {
  let name: String
  let options: [SettingsModelOption]
  var id: String { name }
}

/// Builds the model lists the settings pickers show from the server's catalog.
enum SettingsModelOptions {
  /// The picker tag of `route`; the same model can come from several providers.
  static func key(_ route: ModelRoute) -> String { "\(route.provider):\(route.model)" }

  /// The groups to offer: every available provider's models in server order,
  /// then an "Unavailable" group with the `saved` routes the catalog no longer lists.
  static func groups(providers: [ProviderRecord], saved: [ModelRoute?]) -> [SettingsModelGroup] {
    let loaded = providers.filter(\.available).compactMap { provider -> SettingsModelGroup? in
      let options = provider.models
        .map {
          SettingsModelOption(route: ModelRoute(provider: provider.provider, model: $0.model), label: $0.displayName)
        }
      return options.isEmpty ? nil : SettingsModelGroup(name: provider.name, options: options)
    }
    var known = Set(loaded.flatMap { $0.options.map(\.id) })
    var missing: [SettingsModelOption] = []
    for route in saved.compactMap({ $0 }) where known.insert(key(route)).inserted {
      missing.append(SettingsModelOption(route: route, label: route.model))
    }
    return missing.isEmpty ? loaded : loaded + [SettingsModelGroup(name: "Unavailable", options: missing)]
  }

  /// The route whose key is `key` in `groups`.
  static func route(forKey key: String, in groups: [SettingsModelGroup]) -> ModelRoute? {
    groups.lazy.flatMap(\.options).first { $0.id == key }?.route
  }
}
