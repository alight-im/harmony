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

/// What publishing the catalog changed: how many rows, the Apps refused
/// because their publishing account is not a member of their publisher, and
/// the packages it left unreferenced.
public struct AppCatalogAnswer: Codable, Sendable, Equatable {
  public var changed: Int
  public var refused: [String]
  /// The packages this publication superseded (a patched or dropped
  /// version, a replaced or withdrawn catalog entry) that no `app_versions`
  /// or `app_catalog` row references any more, checked in the same
  /// transaction (PLUGIN_ARCHITECTURE.md, Serving packages).
  public var unreferenced: [UnreferencedAppPackage]

  public init(changed: Int, refused: [String], unreferenced: [UnreferencedAppPackage] = []) {
    self.changed = changed
    self.refused = refused
    self.unreferenced = unreferenced
  }
}

/// A package no row references: the App, the hash of its bytes, and the
/// file store key its last row named.
public struct UnreferencedAppPackage: Codable, Sendable, Hashable {
  public var app: String
  public var sha256: String
  public var file: String

  public init(app: String, sha256: String, file: String) {
    self.app = app
    self.sha256 = sha256
    self.file = file
  }
}
