/// One row of `plugin_hooks`: a hook an App's plugin registered
/// (docs/PLUGIN_ARCHITECTURE.md, Hooks).
public struct PluginHookRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  public var app: String
  /// The plugin's own name for the hook.
  public var hook: String
  public var event: PluginHookEvent
  /// The operation of the App's HSR plugin to call.
  public var operation: String
  /// For page events, the one page watched; nil for every page.
  public var page: String?
  public var created: Int64
  public var updated: Int64

  public var id: String { "\(app)/\(hook)" }

  public init(
    owner: String, app: String, hook: String, event: PluginHookEvent, operation: String, page: String? = nil,
    created: Int64, updated: Int64
  ) {
    self.owner = owner
    self.app = app
    self.hook = hook
    self.event = event
    self.operation = operation
    self.page = page
    self.created = created
    self.updated = updated
  }
}

/// What a hook fires on (docs/PLUGIN_ARCHITECTURE.md, Hooks). New events are
/// new cases, each with its row in the spec's table.
public enum PluginHookEvent: String, Codable, Sendable, CaseIterable {
  /// A page was created, updated or deleted.
  case pageUpdated = "page.updated"
}

/// What happened to a page, in a `page.updated` notification.
public enum PageChange: String, Codable, Sendable {
  case created
  case updated
  case deleted
}
