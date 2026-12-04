/// Arguments of `harmony-model-endpoint-add`: a custom endpoint to check and
/// keep (docs/apps Data, Custom endpoints). The server lists its models
/// through `device` and saves it only when that works; the outcome is read
/// with `harmony-model-endpoint-request`.
public struct ModelEndpointAdd: Codable, Sendable, Equatable {
  public var request: String
  public var name: String
  public var address: String
  /// Empty for an endpoint that takes no key.
  public var apiKey: String
  /// The context size in tokens, when the person knows it.
  public var contextSize: Int64?
  /// The computer that reaches the endpoint.
  public var device: String
  public var at: Int64

  public init(
    request: String, name: String, address: String, apiKey: String = "", contextSize: Int64? = nil,
    device: String, at: Int64
  ) {
    self.request = request
    self.name = name
    self.address = address
    self.apiKey = apiKey
    self.contextSize = contextSize
    self.device = device
    self.at = at
  }
}
