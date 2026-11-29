// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A managed KwiftDB cluster.
public struct HSRACSDatabase: Codable, Sendable, Equatable {
  /// The cluster id.
  public var id: String
  /// Its name.
  public var name: String
  /// Its project.
  public var project: String?
  /// Its region.
  public var region: String?
  /// Its KwiftDB version.
  public var version: String?
  /// Its storage in GiB.
  public var storageGib: Int?
  /// How many replicas it runs.
  public var replicas: Int?
  /// Where clients connect.
  public var endpoint: String?
  /// The host it runs on.
  public var host: String?
  /// Its desired state.
  public var state: String?
  /// The state its host reported: `available` or `failed`.
  public var reported: String?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Database from its parts.
  public init(
    id: String, name: String, project: String? = nil, region: String? = nil, version: String? =
    nil, storageGib: Int? = nil, replicas: Int? = nil, endpoint: String? = nil, host: String? =
    nil, state: String? = nil, reported: String? = nil, createdAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.project = project
    self.region = region
    self.version = version
    self.storageGib = storageGib
    self.replicas = replicas
    self.endpoint = endpoint
    self.host = host
    self.state = state
    self.reported = reported
    self.createdAt = createdAt
  }
}
