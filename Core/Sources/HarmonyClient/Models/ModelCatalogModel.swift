import HarmonyCore
import Observation

/// The models the server offers, for the model picker.
@MainActor
@Observable
public final class ModelCatalogModel {
  /// Every provider the server publishes, available or not.
  public private(set) var providers: [ProviderRecord] = []
  /// Whether the server has confirmed ``providers``; false is "not synced
  /// yet" (or offline), not "no providers".
  public private(set) var isSynced = false
  /// The last failure of the subscription.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection

  public init(connection: HarmonyConnection) {
    self.connection = connection
  }

  /// The providers whose models can be used now.
  public var availableProviders: [ProviderRecord] { providers.filter(\.available) }

  /// Subscribes to the catalog until the calling task is cancelled.
  public func run() async {
    do {
      for try await snapshot in connection.models() {
        providers = snapshot.value
        isSynced = snapshot.isSynced
      }
    } catch {
      failure = error
    }
  }

  /// The catalog entry for `route`, read in V2 spelling so routes imported
  /// from V1 (`gateway/codex:…`) find their model too.
  public func model(for route: ModelRoute) -> CatalogModel? {
    let route = route.v2
    return providers.first { $0.provider == route.provider }?.models.first { $0.model == route.model }
  }

  /// The name to show for `route`: the catalog's, or the model id when the
  /// catalog does not list it.
  public func displayName(for route: ModelRoute) -> String {
    model(for: route)?.displayName ?? route.model
  }

  /// The thinking levels `route` supports; empty when it has none.
  public func reasoningEfforts(for route: ModelRoute) -> [String] {
    model(for: route)?.reasoningEfforts ?? []
  }
}
