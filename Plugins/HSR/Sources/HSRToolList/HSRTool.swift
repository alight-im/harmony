/// One script API function in the tool list (PLUGIN_ARCHITECTURE.md, Tool
/// discovery).
public struct HSRTool: Sendable, Equatable, Codable {
  /// The name as a script calls it, such as `HSR.files.read`.
  public let name: String
  /// The plugin it belongs to, such as `HSR` or `HSRSwift`.
  public let plugin: String
  /// The function's full signature.
  public let header: String
  /// What it does, from its doc comment.
  public let description: String

  public init(name: String, plugin: String, header: String, description: String) {
    self.name = name
    self.plugin = plugin
    self.header = header
    self.description = description
  }
}
