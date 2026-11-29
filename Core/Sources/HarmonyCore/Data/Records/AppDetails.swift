/// What the Plugins pages show about one version of an App, read from its
/// `.hsr` by the server when it is uploaded (PLUGIN_ARCHITECTURE.md, The
/// Plugins page).
public struct AppDetails: Codable, Sendable, Equatable {
  /// One function of the App's HSR plugin.
  public struct Function: Codable, Sendable, Hashable, Identifiable {
    /// As a script calls it: `Aven.rooms`.
    public var name: String
    public var header: String
    public var description: String
    /// Whether it only reads (`read`) or changes something (`write`).
    public var access: String

    public var id: String { name }

    public init(name: String, header: String, description: String, access: String) {
      self.name = name
      self.header = header
      self.description = description
      self.access = access
    }
  }

  public var name: String
  public var summary: String
  public var description: String
  /// Its publisher's id (``PublisherRecord``), such as `harmony`; the name
  /// people read is the publisher's, never stored with the App. Kept under
  /// the key `developer`, which packages and stored rows already use.
  public var publisher: String
  /// The icon's key in the file store; nil when the App has none.
  public var icon: String?
  /// Whether the App has a UI, an HSR plugin and a Helper.
  public var hasUI: Bool
  public var hasPlugin: Bool
  public var hasHelper: Bool
  /// The plugin's functions; empty without a plugin.
  public var functions: [Function]
  /// The script module its functions are called through (`HSRCairn`); nil
  /// for an App without one.
  public var module: String?
  /// The functions the Work prompt lists for it (PLUGIN_ARCHITECTURE.md,
  /// Tool discovery); nil for its first 10.
  public var coreTools: [String]?
  /// The version control system whose code review adapter the App's plugin
  /// is (docs/REVIEW.md, Adapters); nil for most Apps.
  public var versionControl: VersionControlDeclaration?

  public init(
    name: String, summary: String, description: String, publisher: String, icon: String?,
    hasUI: Bool, hasPlugin: Bool, hasHelper: Bool, functions: [Function], module: String? = nil,
    coreTools: [String]? = nil, versionControl: VersionControlDeclaration? = nil
  ) {
    self.versionControl = versionControl
    self.module = module
    self.coreTools = coreTools
    self.name = name
    self.summary = summary
    self.description = description
    self.publisher = publisher
    self.icon = icon
    self.hasUI = hasUI
    self.hasPlugin = hasPlugin
    self.hasHelper = hasHelper
    self.functions = functions
  }

  enum CodingKeys: String, CodingKey {
    case name, summary, description, icon, hasUI, hasPlugin, hasHelper, functions, module, coreTools, versionControl
    case publisher = "developer"
  }

  /// "Read", or "Read and Write" when a function changes something.
  public var capabilities: String {
    functions.contains { $0.access == "write" } ? "Read and Write" : "Read"
  }
}
