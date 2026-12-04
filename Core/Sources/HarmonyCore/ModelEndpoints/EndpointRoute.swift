import ModelBoard

/// A model of a custom endpoint as a ``ModelRoute`` names it: the `custom`
/// provider and `<login>/<model id>`, so two endpoints may both serve a model
/// of one id (docs/apps Data, Custom endpoints). The id is the endpoint's own
/// and is never matched to the catalog by name.
public struct EndpointRoute: Sendable, Equatable {
  /// The endpoint's id in `model_endpoints`.
  public var login: String
  /// The id the endpoint lists the model under; it may contain `/`.
  public var model: String

  public init(login: String, model: String) {
    self.login = login
    self.model = model
  }

  /// The endpoint model `route` names, or nil for any other route.
  public init?(_ route: ModelRoute) {
    guard route.provider == Service.custom.rawValue else { return nil }
    self.init(id: route.model)
  }

  /// Reads `<login>/<model id>`.
  public init?(id: String) {
    let parts = id.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
    self.init(login: String(parts[0]), model: String(parts[1]))
  }

  /// `<login>/<model id>`.
  public var id: String { "\(login)/\(model)" }

  public var route: ModelRoute { ModelRoute(provider: Service.custom.rawValue, model: id) }
}
