/// Arguments of `harmony-model-endpoint-context`: a context size the person
/// sets for a custom endpoint, for every model or for `model` alone; nil
/// clears it.
public struct ModelEndpointContext: Codable, Sendable, Equatable {
  public var endpoint: String
  public var contextSize: Int64?
  public var model: String?

  public init(endpoint: String, contextSize: Int64?, model: String? = nil) {
    self.endpoint = endpoint
    self.contextSize = contextSize
    self.model = model
  }
}
