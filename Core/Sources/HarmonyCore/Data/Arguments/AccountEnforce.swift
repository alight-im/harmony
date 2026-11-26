/// Arguments of `harmony-account-enforce`.
public struct AccountEnforce: Codable, Sendable, Equatable {
  public var enforce: Bool

  public init(enforce: Bool) {
    self.enforce = enforce
  }
}
