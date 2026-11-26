/// Arguments of `harmony-account-owner`: the server's owner account
/// (`HARMONY_OWNER`) and when it was set.
public struct AccountOwnerMark: Codable, Sendable {
  public var owner: String
  public var at: Int64

  public init(owner: String, at: Int64) {
    self.owner = owner
    self.at = at
  }
}
