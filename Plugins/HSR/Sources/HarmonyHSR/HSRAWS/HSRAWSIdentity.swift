// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// Who the AWS credentials are (`aws sts get-caller-identity`).
public struct HSRAWSIdentity: Codable, Sendable, Equatable {
  /// The account id.
  public var account: String
  /// The caller's ARN.
  public var arn: String
  /// The caller's unique id.
  public var userId: String

  /// A Identity from its parts.
  public init(account: String, arn: String, userId: String) {
    self.account = account
    self.arn = arn
    self.userId = userId
  }
}
