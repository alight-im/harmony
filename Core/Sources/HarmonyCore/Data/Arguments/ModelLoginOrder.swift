/// Arguments of `harmony-model-login-order`: the caller's login ids in the
/// order rotation tries them.
public struct ModelLoginOrder: Codable, Sendable, Equatable {
  public var logins: [String]

  public init(logins: [String]) {
    self.logins = logins
  }
}
