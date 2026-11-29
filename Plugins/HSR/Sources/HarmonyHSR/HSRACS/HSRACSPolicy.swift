// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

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
