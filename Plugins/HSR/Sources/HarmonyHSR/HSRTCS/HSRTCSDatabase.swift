// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A managed KwiftDB cluster.
public struct HSRTCSDatabase: Codable, Sendable, Equatable {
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
