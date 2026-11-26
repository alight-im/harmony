/// One App as the Plugins pages show it: the account's own (installed) or one
/// the catalog offers (`harmony-apps`, PLUGIN_ARCHITECTURE.md, The Plugins
/// page).
public struct AppListing: Codable, Sendable, Equatable, Identifiable {
  public var app: String
  /// The version shown: the account's current one, else the catalog's.
  public var version: String
  /// The SHA-256 (lowercase hex) of that version's `.hsr`, which a device
  /// checks before installing it.
  public var sha256: String
  public var details: AppDetails
  /// Whether the account has it.
  public var installed: Bool
  public var enabled: Bool
  public var builtIn: Bool
  /// The account's kept versions, newest first; empty when not installed.
  public var versions: [String]
  /// The catalog sections it is shown in.
  public var sections: [AppCatalogRecord.Section]

  public var id: String { app }

  public init(
    app: String, version: String, sha256: String, details: AppDetails, installed: Bool, enabled: Bool,
    builtIn: Bool, versions: [String], sections: [AppCatalogRecord.Section]
  ) {
    self.app = app
    self.version = version
    self.sha256 = sha256
    self.details = details
    self.installed = installed
    self.enabled = enabled
    self.builtIn = builtIn
    self.versions = versions
    self.sections = sections
  }
}
