/// An App the operator publishes on the server (`harmony app publish`): what
/// the server reads instead of the `.hsr` itself, which it never opens, so a
/// large App costs it no memory (PLUGIN_ARCHITECTURE.md, The Plugins page).
///
/// Kept as `<data>/apps/<app>.app` (Kten) next to the `.hsr` in the file
/// store at `apps/<app>/<version>.hsr`.
public struct AppPublication: Codable, Sendable, Equatable {
  public var app: String
  public var version: String
  public var size: Int64
  public var sha256: String
  public var details: AppDetails
  /// The Plugins page sections it is shown in.
  public var sections: [AppCatalogRecord.Section]
  /// Whether every account gets it, enabled the first time (Swift Tools, Cairn, …).
  public var builtIn: Bool
  /// The publisher it is published as, which harmonyd checks: its
  /// `members` must hold ``publishedBy`` (docs/DATA.md, Publishers). Nil in
  /// descriptions written before publishers were checked, read as the
  /// details' publisher.
  public var publisher: String?
  /// The account that published it, as the server identified the
  /// publishing CLI's sign-in; nil before publishers were checked, read as
  /// the server's owner.
  public var publishedBy: String?
  /// Every function of the App, for `app_functions` (docs/DATA.md, App
  /// functions); nil for an App without them and in descriptions written
  /// before. Never sent to devices: ``details`` lists only the ungrouped ones.
  public var functions: [AppDetails.Function]?

  public init(
    app: String, version: String, size: Int64, sha256: String, details: AppDetails,
    sections: [AppCatalogRecord.Section], builtIn: Bool, publisher: String? = nil, publishedBy: String? = nil,
    functions: [AppDetails.Function]? = nil
  ) {
    self.functions = functions
    self.publisher = publisher
    self.publishedBy = publishedBy
    self.app = app
    self.version = version
    self.size = size
    self.sha256 = sha256
    self.details = details
    self.sections = sections
    self.builtIn = builtIn
  }

  /// The `.hsr`'s key in the shared part of the file store.
  public var fileKey: String { "apps/\(app)/\(version).hsr" }

  /// The icon's key, when the App has one.
  public static func iconKey(app: String, version: String) -> String { "apps/\(app)/\(version).png" }
}
