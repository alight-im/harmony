// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// An API key's metadata; its token is shown once, when it is created, and never again.
public struct HSRACSAPIKey: Codable, Sendable, Equatable {
  /// The key id.
  public var id: String
  /// Its name.
  public var name: String
  /// The principal it acts as.
  public var principal: String
  /// Whether it is disabled.
  public var disabled: Bool?
  /// When it was created (ISO 8601).
  public var createdAt: String?
  /// When it expires (ISO 8601).
  public var expiresAt: String?
  /// When it was last used (ISO 8601).
  public var lastUsedAt: String?

  /// A APIKey from its parts.
  public init(
    id: String, name: String, principal: String, disabled: Bool? = nil, createdAt: String? =
    nil, expiresAt: String? = nil, lastUsedAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.principal = principal
    self.disabled = disabled
    self.createdAt = createdAt
    self.expiresAt = expiresAt
    self.lastUsedAt = lastUsedAt
  }
}
