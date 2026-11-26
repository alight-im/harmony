/// An HSR plugin's text for the model: a very small description of which
/// tools to load to use it, and its skill, a more complete guide sent once
/// one of its tools is loaded (PLUGIN_ARCHITECTURE.md, Tool discovery).
public struct HSRPlugin: Sendable, Equatable {
  public let name: String
  public let summary: String
  public let skill: String

  public init(name: String, summary: String, skill: String) {
    self.name = name
    self.summary = summary
    self.skill = skill
  }
}
