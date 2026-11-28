// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A secret's metadata. Values are never part of it: `HSRTCS.revealSecret` reads one only when
/// asked.
public struct HSRTCSSecret: Codable, Sendable, Equatable {
  /// The secret id; `secret://<id-or-name>` references it from worker and instance
  /// environments.
  public var id: String
  /// Its name.
  public var name: String
  /// Its project.
  public var project: String?
  /// Its region.
  public var region: String?
  /// Whether it is disabled; a disabled secret resolves to nothing.
  public var disabled: Bool?
  /// Its versions, oldest first.
  public var versions: [HSRTCSSecretVersion]?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Secret from its parts.
  public init(
    id: String, name: String, project: String? = nil, region: String? = nil, disabled: Bool? =
    nil, versions: [HSRTCSSecretVersion]? = nil, createdAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.project = project
    self.region = region
    self.disabled = disabled
    self.versions = versions
    self.createdAt = createdAt
  }
}
