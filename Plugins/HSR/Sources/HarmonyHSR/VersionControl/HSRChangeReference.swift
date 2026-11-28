/// Which change a code review is about, as its system names it: Harmony's
/// `ChangeReference` on the plugin side (docs/REVIEW.md, Harmony's model of
/// a change). The JSON fields are Harmony's.
public struct HSRChangeReference: Codable, Sendable, Hashable {
  public var system: String
  public var repository: String
  public var change: String

  public init(system: String, repository: String, change: String) {
    self.system = system
    self.repository = repository
    self.change = change
  }
}
