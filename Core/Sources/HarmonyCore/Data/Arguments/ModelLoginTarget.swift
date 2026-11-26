/// Arguments of `harmony-model-login-delete`: the login to remove.
public struct ModelLoginTarget: Codable, Sendable, Equatable {
  public var login: String

  public init(login: String) {
    self.login = login
  }
}
