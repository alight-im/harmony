/// Arguments of `harmony-model-login-start`: a new sign-in with `provider`
/// whose browser comes back to the app's loopback listener on `port`.
public struct ModelLoginStart: Codable, Sendable, Equatable {
  public var request: String
  public var provider: ModelLoginProvider
  public var port: Int64
  public var at: Int64
  /// The computer the login is for (a `tunnel_devices` id; the Cloud's for
  /// Cloud), which holds it; nil when the app names none.
  public var device: String?

  public init(request: String, provider: ModelLoginProvider, port: Int64, at: Int64, device: String? = nil) {
    self.device = device
    self.request = request
    self.provider = provider
    self.port = port
    self.at = at
  }
}
