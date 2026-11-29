// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// What a delete or terminate removed.
public struct HSRACSDeleted: Codable, Sendable, Equatable {
  /// The id of what was removed.
  public var id: String

  /// A Deleted from its parts.
  public init(id: String) {
    self.id = id
  }
}
