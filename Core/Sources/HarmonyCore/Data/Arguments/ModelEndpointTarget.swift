/// Names one custom endpoint, or one being checked.
public struct ModelEndpointTarget: Codable, Sendable, Equatable {
  public var endpoint: String

  public init(endpoint: String) { self.endpoint = endpoint }
}
