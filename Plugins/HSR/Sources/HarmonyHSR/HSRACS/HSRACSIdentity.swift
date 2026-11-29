// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// Who the ACS credentials are: the caller's principal, from `GET v1/iam/whoami`.
public struct HSRACSIdentity: Codable, Sendable, Equatable {
  /// The principal's ARN, such as `arn:acs:iam::proj:user/u-1`.
  public var arn: String
  /// `user`, `service-account`, `role` or `admin`.
  public var kind: String
  /// The principal's id.
  public var id: String
  /// The principal's name.
  public var name: String

  /// A Identity from its parts.
  public init(arn: String, kind: String, id: String, name: String) {
    self.arn = arn
    self.kind = kind
    self.id = id
    self.name = name
  }
}
