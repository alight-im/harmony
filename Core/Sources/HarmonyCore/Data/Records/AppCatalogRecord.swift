/// One row of `app_catalog`: an App the server offers everyone, published
/// like `providers` (PLUGIN_ARCHITECTURE.md, The Plugins page).
public struct AppCatalogRecord: Codable, Sendable, Equatable, Identifiable {
  /// A section of the Plugins page.
  public enum Section: String, Codable, Sendable, CaseIterable {
    case popular
    case new
  }

  public var app: String
  public var version: String
  /// The `.hsr`'s key in the shared part of the file store.
  public var file: String
  public var size: Int64
  public var sha256: String
  public var details: AppDetails
  public var sections: [Section]
  public var updated: Int64

  public var id: String { app }

  public init(
    app: String, version: String, file: String, size: Int64, sha256: String, details: AppDetails,
    sections: [Section], updated: Int64
  ) {
    self.app = app
    self.version = version
    self.file = file
    self.size = size
    self.sha256 = sha256
    self.details = details
    self.sections = sections
    self.updated = updated
  }
}
