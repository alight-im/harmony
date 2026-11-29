// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A worker: a Lambda-style Swift function with numbered versions and a deployed `live` one.
public struct HSRACSFunction: Codable, Sendable, Equatable {
  /// The function id.
  public var id: String
  /// Its name.
  public var name: String
  /// Its project.
  public var project: String?
  /// Its region.
  public var region: String?
  /// The executable it runs.
  public var entrypoint: String?
  /// Its memory limit in MiB.
  public var memoryMib: Int?
  /// Its time limit per invocation.
  public var timeoutSeconds: Int?
  /// The deployed version, nil before the first deploy.
  public var live: Int?
  /// Its published versions, oldest first.
  public var versions: [HSRACSFunctionVersion]?
  /// Alias names and the versions they point to.
  public var aliases: [String: Int]?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Function from its parts.
  public init(
    id: String, name: String, project: String? = nil, region: String? = nil, entrypoint: String?
    = nil, memoryMib: Int? = nil, timeoutSeconds: Int? = nil, live: Int? = nil, versions:
    [HSRACSFunctionVersion]? = nil, aliases: [String: Int]? = nil, createdAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.project = project
    self.region = region
    self.entrypoint = entrypoint
    self.memoryMib = memoryMib
    self.timeoutSeconds = timeoutSeconds
    self.live = live
    self.versions = versions
    self.aliases = aliases
    self.createdAt = createdAt
  }
}
