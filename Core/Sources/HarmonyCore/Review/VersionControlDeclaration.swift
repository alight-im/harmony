/// An App's statement, in its `.hsr`, that its HSR plugin adapts a version
/// control system for code review (docs/REVIEW.md, Adapters).
public struct VersionControlDeclaration: Codable, Sendable, Hashable {
  /// The system's id: `cairn`, `github`, `git`.
  public var system: String
  /// The name people read: `Cairn`.
  public var name: String

  public init(system: String, name: String) {
    self.system = system
    self.name = name
  }
}
