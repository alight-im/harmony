/// One custom endpoint of the account, one row of `model_endpoints`
/// (docs/apps Data, Custom endpoints). It is not a model login: builds from
/// before endpoints never read this table.
///
/// The row syncs to the account's devices, so it holds no key; that is in
/// `model_secrets`, which no device query reads.
public struct ModelEndpointRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// The computer that reaches it, and holds it.
  public var device: String
  public var endpoint: String
  /// The name the person gives it, shown where its models are listed.
  public var name: String
  /// The base address, as ``EndpointAddress`` writes it.
  public var address: String
  /// The model ids it listed.
  public var served: [String]
  /// The context sizes its model list gave.
  public var modelContexts: [ModelContextSize]?
  /// The context size in tokens the person set for every model.
  public var contextSize: Int64?
  /// The context sizes the person set for single models. Kept apart from
  /// ``modelContexts``, which each new model list replaces.
  public var setContexts: [ModelContextSize]?
  /// The models the person chose the light version for.
  public var lightModels: [String]?
  /// Why its models could not be listed the last time; nil when they were.
  public var problem: String?
  public var created: Int64
  public var updated: Int64

  public init(
    owner: String, device: String, endpoint: String, name: String, address: String, served: [String],
    modelContexts: [ModelContextSize]? = nil, contextSize: Int64? = nil,
    setContexts: [ModelContextSize]? = nil,
    lightModels: [String]? = nil, problem: String? = nil,
    created: Int64, updated: Int64
  ) {
    self.owner = owner
    self.device = device
    self.endpoint = endpoint
    self.name = name
    self.address = address
    self.served = served
    self.modelContexts = modelContexts
    self.contextSize = contextSize
    self.setContexts = setContexts
    self.lightModels = lightModels
    self.problem = problem
    self.created = created
    self.updated = updated
  }
}
