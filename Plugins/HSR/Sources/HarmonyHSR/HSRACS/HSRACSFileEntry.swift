// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// One direct child of a vault folder: a file or a folder.
public struct HSRACSFileEntry: Codable, Sendable, Equatable {
  /// Its name inside the folder.
  public var name: String
  /// `file` or `folder`.
  public var kind: String
  /// A file's size in bytes.
  public var size: Int?
  /// How many versions a file has.
  public var versions: Int?
  /// When a file last changed (ISO 8601).
  public var modifiedAt: String?

  /// A FileEntry from its parts.
  public init(
    name: String, kind: String, size: Int? = nil, versions: Int? = nil, modifiedAt: String? =
    nil
  ) {
    self.name = name
    self.kind = kind
    self.size = size
    self.versions = versions
    self.modifiedAt = modifiedAt
  }
}
