/// One custom endpoint as the apps and the CLI see it
/// (`harmony-model-endpoints`).
public struct ModelEndpoint: Codable, Sendable, Equatable, Identifiable {
  public var endpoint: String
  public var name: String
  public var address: String
  public var device: String
  public var served: [String]
  /// The size the person set for every model.
  public var contextSize: Int64?
  /// The sizes the person set for single models.
  public var setContexts: [ModelContextSize]?
  /// The models the person chose the light version for.
  public var lightModels: [String]?
  /// The sizes the endpoint's model list gave.
  public var modelContexts: [ModelContextSize]?
  public var problem: String?
  /// Whether the account's plan includes custom endpoints now.
  public var allowed: Bool

  public var id: String { endpoint }

  public init(_ record: ModelEndpointRecord, allowed: Bool) {
    endpoint = record.endpoint
    name = record.name
    address = record.address
    device = record.device
    served = record.served
    contextSize = record.contextSize
    setContexts = record.setContexts
    lightModels = record.lightModels
    modelContexts = record.modelContexts
    problem = record.problem
    self.allowed = allowed
  }
}
