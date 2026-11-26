/// One row of the `default_models` table: the model the server uses for a
/// scope when an account chose none.
public struct DefaultModelRecord: Codable, Sendable, Equatable, Identifiable {
  /// `default` for everyone, a plan id, `owner`, `background` for background work,
  /// or `background.<plan id>` / `background.owner` for background work of one plan.
  public var scope: String
  public var route: ModelRoute

  public var id: String { scope }

  public init(scope: String, route: ModelRoute) {
    self.scope = scope
    self.route = route
  }
}
