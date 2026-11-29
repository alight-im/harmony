// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A secret's metadata. Values are never part of it: `HSRACS.revealSecret` reads one only when
/// asked.
public struct HSRACSSecret: Codable, Sendable, Equatable {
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
  public var versions: [HSRACSSecretVersion]?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Secret from its parts.
  public init(
    id: String, name: String, project: String? = nil, region: String? = nil, disabled: Bool? =
    nil, versions: [HSRACSSecretVersion]? = nil, createdAt: String? = nil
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
