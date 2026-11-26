/// Arguments of `harmony-model-login-finish`: what the browser brought back
/// to the app's listener, either a `code` and `state` (and, from OpenAI, the
/// issued `client` id) or an `error`.
public struct ModelLoginFinish: Codable, Sendable, Equatable {
  public var request: String
  public var code: String?
  public var state: String?
  public var client: String?
  public var error: String?

  public init(request: String, code: String? = nil, state: String? = nil, client: String? = nil, error: String? = nil) {
    self.request = request
    self.code = code
    self.state = state
    self.client = client
    self.error = error
  }
}
