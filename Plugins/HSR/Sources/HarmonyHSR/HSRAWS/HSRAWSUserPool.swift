// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A Cognito user pool.
public struct HSRAWSUserPool: Codable, Sendable, Equatable {
  /// The pool id.
  public var id: String
  /// Its name.
  public var name: String
  /// When it was created.
  public var creationDate: String?
  /// When it last changed.
  public var lastModifiedDate: String?

  /// A UserPool from its parts.
  public init(
    id: String, name: String, creationDate: String? = nil, lastModifiedDate: String? = nil
  ) {
    self.id = id
    self.name = name
    self.creationDate = creationDate
    self.lastModifiedDate = lastModifiedDate
  }
}
