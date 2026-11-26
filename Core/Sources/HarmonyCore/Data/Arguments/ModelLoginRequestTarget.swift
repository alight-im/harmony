/// Arguments of `harmony-model-login-request`: the sign-in to read.
public struct ModelLoginRequestTarget: Codable, Sendable, Equatable {
  public var request: String

  public init(request: String) {
    self.request = request
  }
}
