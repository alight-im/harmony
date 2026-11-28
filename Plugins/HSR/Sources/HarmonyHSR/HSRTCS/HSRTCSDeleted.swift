// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// What a delete or terminate removed.
public struct HSRTCSDeleted: Codable, Sendable, Equatable {
  /// The id of what was removed.
  public var id: String

  /// A Deleted from its parts.
  public init(id: String) {
    self.id = id
  }
}
