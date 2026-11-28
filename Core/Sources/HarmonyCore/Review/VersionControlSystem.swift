/// A version control system an account can review, and the App that adapts
/// it (docs/REVIEW.md, Adapters).
public struct VersionControlSystem: Codable, Sendable, Hashable, Identifiable {
  public var system: String
  public var name: String
  /// The App whose HSR plugin is the adapter.
  public var app: String
  /// The App's name.
  public var appName: String

  public var id: String { system }

  public init(system: String, name: String, app: String, appName: String) {
    self.system = system
    self.name = name
    self.app = app
    self.appName = appName
  }
}
