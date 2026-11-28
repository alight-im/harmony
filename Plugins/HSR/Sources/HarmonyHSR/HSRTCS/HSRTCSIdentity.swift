// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// Who the TCS credentials are: the caller's principal, from `GET v1/iam/whoami`.
public struct HSRTCSIdentity: Codable, Sendable, Equatable {
  /// The principal's ARN, such as `arn:tcs:iam::proj:user/u-1`.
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
