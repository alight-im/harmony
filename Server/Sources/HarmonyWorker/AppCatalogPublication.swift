import HarmonyCore

/// Arguments of `harmony-app-catalog-publish`: every App the operator has
/// published, the server's owner, and when.
public struct AppCatalogPublication: Codable, Sendable {
  public var apps: [AppPublication]
  /// `HARMONY_OWNER`, who gets the built-in Apps even before an `accounts`
  /// row exists for them.
  public var owner: String?
  public var at: Int64

  public init(apps: [AppPublication], owner: String?, at: Int64) {
    self.apps = apps
    self.owner = owner
    self.at = at
  }
}
