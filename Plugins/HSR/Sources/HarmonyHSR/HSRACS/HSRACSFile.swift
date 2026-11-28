// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A vault file with its version history, as an upload answers it.
public struct HSRACSFile: Codable, Sendable, Equatable {
  /// The file id.
  public var id: String
  /// Its vault.
  public var vault: String
  /// Its path in the vault.
  public var path: String
  /// Its content type.
  public var contentType: String?
  /// Its versions, newest last.
  public var versions: [HSRACSFileVersion]?
  /// Its storage tier: `hot`, `warm` or `cold`.
  public var tier: String?
  /// When it was first written (ISO 8601).
  public var createdAt: String?

  /// A File from its parts.
  public init(
    id: String, vault: String, path: String, contentType: String? = nil, versions:
    [HSRACSFileVersion]? = nil, tier: String? = nil, createdAt: String? = nil
  ) {
    self.id = id
    self.vault = vault
    self.path = path
    self.contentType = contentType
    self.versions = versions
    self.tier = tier
    self.createdAt = createdAt
  }
}
