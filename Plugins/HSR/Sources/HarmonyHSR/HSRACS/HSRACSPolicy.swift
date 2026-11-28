// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An IAM policy.
public struct HSRACSPolicy: Codable, Sendable, Equatable {
  /// The policy id.
  public var id: String
  /// Its name.
  public var name: String
  /// What it is for.
  public var description: String?
  /// Its statements (conditions left out).
  public var statements: [HSRACSStatement]?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Policy from its parts.
  public init(
    id: String, name: String, description: String? = nil, statements: [HSRACSStatement]? = nil,
    createdAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.description = description
    self.statements = statements
    self.createdAt = createdAt
  }
}
