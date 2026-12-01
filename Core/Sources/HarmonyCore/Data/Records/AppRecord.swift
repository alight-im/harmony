/// One row of `apps`: an App the account has (PLUGIN_ARCHITECTURE.md, Every
/// device has every App).
public struct AppRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  public var app: String
  public var name: String
  /// Whether every device keeps it installed and Work can use it.
  public var enabled: Bool
  /// The version devices install while it is enabled.
  public var current: String
  /// True for an App Harmony itself ships (Swift Tools, Cairn, …).
  public var builtIn: Bool
  public var updated: Int64

  public var id: String { app }

  public init(
    owner: String, app: String, name: String, enabled: Bool, current: String, builtIn: Bool = false, updated: Int64
  ) {
    self.owner = owner
    self.app = app
    self.name = name
    self.enabled = enabled
    self.current = current
    self.builtIn = builtIn
    self.updated = updated
  }
}
