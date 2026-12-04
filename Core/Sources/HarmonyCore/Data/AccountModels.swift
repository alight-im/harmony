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
      mine.models = models(of: provider, on: kind.service, logins: linked)
      mine.available = provider.available && !mine.models.isEmpty
      return mine
    }
  }

  /// The models of `provider` that any of `logins` serves.
  ///
  /// The server's published list decides, not the catalog this program was
  /// built with: this runs in the apps too, and an app older than a model
  /// still shows it. The built-in catalog only adds the models it knows
  /// without an id for `service`, which a login lists under their raw id.
  static func models(
    of provider: ProviderRecord, on service: Service, logins: [ModelLoginRecord]
  ) -> [CatalogModel] {
    var models = provider.models.filter { model in logins.contains { ServedModels.serves($0, id: model.model) } }
    var known = Set(models.map(\.model))
    for model in ModelCatalogOrder.newestFirst where !model.remoteIDs.contains(where: { $0.service == service }) {
      guard let id = ServedModels.id(of: model, on: service, logins: logins), known.insert(id).inserted else { continue }
      models.append(CatalogModel(
        model: id, displayName: model.displayName, namespace: model.identity.family.displayName,
        reasoningEfforts: model.capabilities.reasoningEfforts))
    }
    return models
  }
}
