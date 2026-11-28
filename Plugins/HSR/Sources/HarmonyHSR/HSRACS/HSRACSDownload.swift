// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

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
