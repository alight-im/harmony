import ModelBoard
import KwiftDB
import ModelBoard

/// The models an account can use: each provider of the catalog, with only the
/// models its logins serve, or that Harmony serves everyone (docs/DATA.md,
/// Model logins, served models). What `harmony-models` answers, and what the
/// agents' model lists search.
public enum AccountModels {
  /// The providers `owner` sees, in the catalog's order.
  public static func providers(of owner: String, in rows: HarmonyRows) async throws -> [ProviderRecord] {
    let logins = try await rows.all(ModelLoginRecord.self, where: [.equals("owner", owner)])
      .sorted { ($0.order, $0.created) < ($1.order, $1.created) }
    return try await rows.all(ProviderRecord.self).map { provider in
      guard let kind = ModelLoginProvider(catalogProvider: provider.provider) else { return provider }
      var mine = provider
      let linked = logins.filter { $0.provider == kind }
      guard !linked.isEmpty else {
        // Without a login of its own, only what Harmony serves everyone
        // (Accounts: Harmony-served models).
        if provider.harmonyServes == true {
          mine.models = provider.models.filter { HarmonyServedModels.serves($0.model) }
          mine.available = provider.available && !mine.models.isEmpty
        } else {
          mine.available = false
        }
        return mine
      }
      // Only the models a login of the account serves, under the id that
      // login uses (docs/DATA.md, Model logins, served models).
      let published = Dictionary(provider.models.map { ($0.model, $0) }, uniquingKeysWith: { first, _ in first })
      mine.models = ModelCatalogOrder.newestFirst.compactMap { model in
        guard let id = ServedModels.id(of: model, on: kind.service, logins: linked) else { return nil }
        return published[id] ?? CatalogModel(
          model: id, displayName: model.displayName, namespace: model.identity.family.displayName,
          reasoningEfforts: model.capabilities.reasoningEfforts)
      }
      mine.available = provider.available && !mine.models.isEmpty
      return mine
    }
  }
}
