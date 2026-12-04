import ModelBoard

/// Custom endpoints' models beside the catalog's (docs/apps Data, Custom
/// endpoints).
///
/// `harmony-models` never lists them, so that builds from before endpoints
/// see none: each build that knows them reads `harmony-model-endpoints` and
/// merges here.
public enum EndpointCatalog {
  /// `providers` with the models of every endpoint the plan allows under the
  /// `custom` service, grouped by the endpoint's name.
  public static func adding(_ endpoints: [ModelEndpoint], to providers: [ProviderRecord]) -> [ProviderRecord] {
    let families = Set(ModelCatalog.all.map { $0.identity.family.displayName.lowercased() })
    let models = endpoints.filter(\.allowed).flatMap { endpoint in
      // An endpoint named like a model family would be listed among it.
      let name = families.contains(endpoint.name.lowercased()) ? "\(endpoint.name) endpoint" : endpoint.name
      return endpoint.served.map { id in
        CatalogModel(
          model: EndpointRoute(login: endpoint.endpoint, model: id).id, displayName: id, namespace: name,
          reasoningEfforts: [])
      }
    }
    guard !models.isEmpty else { return providers }
    var providers = providers
    if let index = providers.firstIndex(where: { $0.provider == Service.custom.rawValue }) {
      providers[index].models += models
      providers[index].available = true
    } else {
      providers.append(ProviderRecord(
        provider: Service.custom.rawValue, name: "Custom endpoints", available: true, models: models))
    }
    return providers
  }
}
