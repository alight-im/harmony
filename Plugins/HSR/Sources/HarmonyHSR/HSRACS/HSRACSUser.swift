// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// An IAM user. Identity is global: every region has the same users.
public struct HSRACSUser: Codable, Sendable, Equatable {
  /// The user id.
  public var id: String
  /// Their name.
  public var name: String
  /// Their email.
  public var email: String?
  /// Their groups.
  public var groups: [String]?
  /// The policies attached to them.
  public var policies: [String]?
  /// Whether they are disabled.
  public var disabled: Bool?
  /// When they were created (ISO 8601).
  public var createdAt: String?

  /// A User from its parts.
  public init(
    id: String, name: String, email: String? = nil, groups: [String]? = nil, policies: [String]?
    = nil, disabled: Bool? = nil, createdAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.email = email
    self.groups = groups
    self.policies = policies
    self.disabled = disabled
    self.createdAt = createdAt
  }
}
