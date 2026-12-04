/// Arguments of `harmony-model-endpoint-light`: whether chats on one model of
/// a custom endpoint take the light version.
public struct ModelEndpointLight: Codable, Sendable, Equatable {
  public var endpoint: String
  public var model: String
  public var light: Bool

  public init(endpoint: String, model: String, light: Bool) {
    self.endpoint = endpoint
    self.model = model
    self.light = light
  }
}
