// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A vault: a hierarchical, versioned file namespace (ACS's storage; not an S3 clone).
public struct HSRACSVault: Codable, Sendable, Equatable {
  /// The vault id.
  public var id: String
  /// Its name.
  public var name: String
  /// Its project.
  public var project: String?
  /// Its home region.
  public var region: String?
  /// The regions it replicates to.
  public var replicas: [String]?
  /// When it was created (ISO 8601).
  public var createdAt: String?
  /// Its tags.
  public var tags: [String: String]?

  /// A Vault from its parts.
  public init(
    id: String, name: String, project: String? = nil, region: String? = nil, replicas: [String]?
    = nil, createdAt: String? = nil, tags: [String: String]? = nil
  ) {
    self.id = id
    self.name = name
    self.project = project
    self.region = region
    self.replicas = replicas
    self.createdAt = createdAt
    self.tags = tags
  }
}
