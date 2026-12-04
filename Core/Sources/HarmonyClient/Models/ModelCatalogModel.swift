import HarmonyCore
import Observation

/// The models the server offers, for the model picker.
@MainActor
@Observable
public final class ModelCatalogModel {
  /// Every provider the server publishes, available or not, with the
  /// account's custom endpoints' models.
  public var providers: [ProviderRecord] { EndpointCatalog.adding(endpoints, to: published) }
  /// The account's custom endpoints.
  public private(set) var endpoints: [ModelEndpoint] = []
  private var published: [ProviderRecord] = []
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

  private let live = LiveSnapshots()

  /// Subscribes to the catalog until the calling task is cancelled.
  public func run() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await self.followEndpoints() }
      group.addTask { await self.followPublished() }
    }
  }

  private func followEndpoints() async {
    do {
      for try await snapshot in connection.modelEndpoints() { endpoints = snapshot.value }
    } catch {
      failure = error
    }
  }

  private func followPublished() async {
    do {
      for try await snapshot in connection.models() {
        let rows = snapshot.value.flatMap { provider in
          provider.models.map { LiveRow("\(provider.provider) \($0.model)", $0.displayName) }
        }
        live.apply(rows, isSynced: snapshot.isSynced) {
          self.published = snapshot.value
          self.isSynced = snapshot.isSynced
        }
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

  /// The model to offer when the safeguards of `route`'s model, named
  /// `stopped`, refused a message: the newest older one of the same line that
  /// can be used now, such as Opus 5.5 for Opus 5.6. Nil when there is none.
  public func alternative(to route: ModelRoute, stopped: String) -> CatalogModel? {
    let route = route.v2
    let current = ModelLine(route.model)
    return availableProviders.first { $0.provider == route.provider }?.models
      .map { (model: $0, line: ModelLine($0.model)) }
      .filter {
        $0.line.name == current.name && $0.line.version.lexicographicallyPrecedes(current.version)
          && $0.model.displayName != stopped && $0.model.model != stopped
      }
      .max { $0.line.version.lexicographicallyPrecedes($1.line.version) }?.model
  }

  /// The thinking levels `route` supports; empty when it has none.
  public func reasoningEfforts(for route: ModelRoute) -> [String] {
    model(for: route)?.reasoningEfforts ?? []
  }
}

/// A model id split into its line and version: `claude-opus-5-6` is version
/// 5.6 of `claude-opus`.
private struct ModelLine {
  var name: String
  var version: [Int]

  init(_ id: String) {
    let words = id.split { $0 == "-" || $0 == "." }
    name = words.filter { Int($0) == nil }.joined(separator: "-")
    // A longer number is a release date, not part of the version.
    version = words.compactMap { Int($0) }.filter { $0 < 1_000 }
  }
}
