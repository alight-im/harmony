/// Which change a review is about, as its version control system names it
/// (docs/REVIEW.md, Harmony's model of a change).
public struct ChangeReference: Codable, Sendable, Hashable {
  /// The system's id, such as `cairn`, `github` or `git`.
  public var system: String
  /// The repository: `tessera`, `owner/name`, or a folder for plain git.
  public var repository: String
  /// The change: a changeset request number, a pull request number, a branch.
  public var change: String

  public init(system: String, repository: String, change: String) {
    self.system = system
    self.repository = repository
    self.change = change
  }

  /// `cairn tessera#512`, as people and logs read it.
  public var label: String { "\(system) \(repository)#\(change)" }
}
