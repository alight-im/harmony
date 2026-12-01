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

/// What publishing the catalog changed: how many rows, and the Apps refused
/// because their publishing account is not a member of their publisher.
public struct AppCatalogAnswer: Codable, Sendable, Equatable {
  public var changed: Int
  public var refused: [String]

  public init(changed: Int, refused: [String]) {
    self.changed = changed
    self.refused = refused
  }
}
