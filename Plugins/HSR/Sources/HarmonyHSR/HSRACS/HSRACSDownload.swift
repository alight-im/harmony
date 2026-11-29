// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A vault file written to the Work folder.
public struct HSRACSDownload: Codable, Sendable, Equatable {
  /// Where it was written, relative to the Work folder.
  public var path: String
  /// How many bytes were written.
  public var bytes: Int

  /// A Download from its parts.
  public init(path: String, bytes: Int) {
    self.path = path
    self.bytes = bytes
  }
}
