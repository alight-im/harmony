import AI
import Foundation
import HarmonyCore
import Logging
import ModelBoard

/// Turns a stored `ModelRoute` into the AI SDK model and agent profile a
/// reply runs with.
///
/// A route's `provider` is an AI SDK `Service` raw value and its `model` one
/// of that service's remote model ids in the catalog. A route imported from
/// V1 is read through `ModelRoute.v2` first.
struct ModelResolver: Sendable {
  let gateway: Gateway
  /// The server's default model now (`ServerSettings.defaultRoute`).
  let fallback: @Sendable () -> ModelRoute?
  private let logger = Logger(label: "harmony.models")

  /// The catalog model a route names, with the route's own endpoint first so
  /// the reply goes where the person chose.
  ///
  /// A route the catalog does not list for its service is one a login's
  /// model list matched by raw id (docs/DATA.md, Model logins, served
  /// models): the model whose raw id it is gets that endpoint for the reply.
  func model(for stored: ModelRoute) throws -> ModelBoard.Model {
    // Routes imported from V1 keep its gateway spelling.
    let route = stored.v2
    guard let service = Service(rawValue: route.provider) else { throw ResolverError.notInCatalog(route) }
    if service == .custom, route.model == MockModels.id {
      guard MockModels.isEnabled() else {
        throw ResolverError.unavailable(route, reason: "the server does not serve the mock model")
      }
      return MockModels.model
    }
    var model: ModelBoard.Model
    let chosen: RemoteModelID
    if let listed = ModelCatalog.all.first(where: { model in
      model.remoteIDs.contains { $0.service == service && $0.id == route.model }
    }), let remote = listed.remoteIDs.first(where: { $0.service == service && $0.id == route.model }) {
      model = listed
      chosen = remote
    } else {
      let name = route.model.split(separator: "/").last.map(String.init)?.lowercased() ?? route.model.lowercased()
      guard let matched = ModelCatalog.all.first(where: { ServedModels.rawID(of: $0) == name }),
        let backend = gateway.router.backends.first(where: { $0.service == service })
      else { throw ResolverError.notInCatalog(route) }
      model = matched
      chosen = RemoteModelID(service: service, protocol: backend.apiProtocol, region: backend.region, id: route.model)
    }
    model.remoteIDs = [chosen] + model.remoteIDs.filter { $0 != chosen }
    do { _ = try gateway.router.resolve(model) } catch {
      let services = model.remoteIDs.map(\.service.rawValue).joined(separator: ", ")
      throw ResolverError.unavailable(
        route, reason: "\(model.displayName) is served through \(services), and none is set up for you: \(error)")
    }
    return model
  }

  /// GPT 6 Luna, which keeps memory when a person has not chosen a memory
  /// model.
  static let backgroundDefault = ModelRoute(provider: Service.openAI.rawValue, model: "gpt-6-luna")

  /// The model a background job works with: the route it was given, or GPT 6
  /// Luna only when nobody chose one. A route that does not resolve is an
  /// error, never a silent swap to Luna: the job then runs again on the
  /// fallback model, which is what the person's settings ask for.
  func backgroundModel(chosen: ModelRoute?) throws -> ModelBoard.Model {
    guard let chosen else {
      logger.notice("no background model chosen; using the built-in default", metadata: ["route": "\(Self.backgroundDefault)"])
      return try model(for: Self.backgroundDefault)
    }
    return try model(for: chosen)
  }

  /// The profile for a command: its route, else its conversation's, else the
  /// server's default.
  func profile(for command: CommandRecord, in conversation: ConversationRecord?) throws -> AgentProfile {
    guard let route = command.modelRoute ?? conversation?.modelRoute ?? fallback() else { throw ResolverError.noModel }
    var profile = AgentProfile(model: try model(for: route))
    profile.reasoningEffort = (command.thinking ?? conversation?.thinking).flatMap(ReasoningEffort.init(thinking:))
    // One key per person and model: their replies share the instructions and
    // memory at the front of every prompt.
    profile.cacheKey = "harmony:\(command.owner):\(route.provider)/\(route.model)"
    return profile
  }
}

/// Why a reply has no model.
enum ResolverError: Error, LocalizedError {
  case notInCatalog(ModelRoute)
  case unavailable(ModelRoute, reason: String)
  case noModel

  var errorDescription: String? {
    switch self {
    case .notInCatalog(let route): "Unknown model \(route.provider)/\(route.model)."
    case .unavailable(let route, let reason): "\(route.provider)/\(route.model) is unavailable: \(reason)"
    case .noModel: "No model was chosen and the server has no default."
    }
  }
}
