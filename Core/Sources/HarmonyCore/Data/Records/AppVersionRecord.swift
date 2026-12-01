/// One row of `app_versions`: an uploaded `.hsr` of an App; the five newest
/// are kept (PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps).
public struct AppVersionRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  public var app: String
  public var version: String
  /// The `.hsr`'s key in the file store.
  public var file: String
  public var size: Int64
  /// Hex SHA-256 of the file, which devices check before installing it.
  public var sha256: String
  public var details: AppDetails
  public var uploaded: Int64

  public var id: String { version }

  public init(
    owner: String, app: String, version: String, file: String, size: Int64, sha256: String, details: AppDetails,
    uploaded: Int64
  ) {
    self.owner = owner
    self.app = app
    self.version = version
    self.file = file
    self.size = size
    self.sha256 = sha256
    self.details = details
    self.uploaded = uploaded
  }
}
