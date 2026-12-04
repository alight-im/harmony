import AI
import HarmonyCore
import KwiftDB
import Logging
import ModelBoard

/// The model catalog as `providers` rows, which `ServerSetup` publishes so
/// apps read it through `harmony-models` like any other data.
enum CatalogPublisher {
  private static let logger = Logger(label: "harmony.catalog")

  /// - Parameter harmonyServes: Whether the server has Harmony's own
  ///   OpenRouter key, so OpenRouter's free models are served to everyone.
  static func providers(for gateway: Gateway, harmonyServes: Bool) -> [ProviderRecord] {
    var providers: [ProviderRecord] = []
    if MockModels.isEnabled() { providers.append(MockModels.provider) }
    for service in Service.allCases where service != .custom {
      let models = ModelCatalogOrder.newestFirst.flatMap { model in
        model.remoteIDs.filter { $0.service == service }.map { remote in
          CatalogModel(
            model: remote.id,
            displayName: model.displayName,
            namespace: model.identity.family.displayName,
            reasoningEfforts: model.capabilities.reasoningEfforts
          )
        }
      }
      guard !models.isEmpty else { continue }
      // A provider is available when one of its models resolves; why the
      // others do not (most often, no login) is expected, not an error.
      let available = ModelCatalog.all.contains { model in
        guard model.remoteIDs.contains(where: { $0.service == service }) else { return false }
        do {
          _ = try gateway.router.resolve(model)
          return true
        } catch {
          logger.debug("model does not resolve", metadata: ["model": "\(model.displayName)", "error": "\(error)"])
          return false
        }
      }
      providers.append(
        ProviderRecord(
          provider: service.rawValue, name: title(of: service), available: available, models: models,
          harmonyServes: harmonyServes && service == HarmonyServedModels.service ? true : nil
        ))
    }
    return providers
  }

  private static func title(of service: Service) -> String {
    switch service {
    case .nvidiaNIM: "NVIDIA NIM"
    case .openRouter: "OpenRouter"
    default: service.rawValue
    }
  }
}
