/// Arguments of `harmony-model-login-served`: the model ids a login's
/// provider listed for it (docs/DATA.md, Model logins, served models).
public struct ModelLoginServed: Codable, Sendable, Equatable {
  public var owner: String
  public var login: String
  public var served: [String]
  public var at: Int64

  public init(owner: String, login: String, served: [String], at: Int64) {
    self.owner = owner
    self.login = login
    self.served = served
    self.at = at
  }
}
