// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A user of a Cognito user pool.
public struct HSRAWSCognitoUser: Codable, Sendable, Equatable {
  /// Their username.
  public var username: String
  /// Their `email` attribute.
  public var email: String?
  /// `CONFIRMED`, `UNCONFIRMED`, `FORCE_CHANGE_PASSWORD`, …
  public var status: String?
  /// Whether they can sign in.
  public var enabled: Bool
  /// When they were created.
  public var created: String?
  /// Every attribute, by name.
  public var attributes: [String: String]

  /// A CognitoUser from its parts.
  public init(
    username: String, email: String? = nil, status: String? = nil, enabled: Bool, created:
    String? = nil, attributes: [String: String]
  ) {
    self.username = username
    self.email = email
    self.status = status
    self.enabled = enabled
    self.created = created
    self.attributes = attributes
  }
}
