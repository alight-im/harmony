/// What a Work reply's system prompt says about the HSR functions
/// (PLUGIN_ARCHITECTURE.md, Tool discovery): every function's name, each
/// plugin's small description, and the functions the conversation loaded.
public struct AgentWorkTools: Sendable, Equatable {
  /// Every function's name, as a script calls it.
  public var names: [String]
  /// Each plugin's small description of which tools to load to use it.
  public var plugins: [String]
  /// The loaded functions, each as its header and description.
  public var loaded: [String]
  /// The skills of the plugins the loaded functions belong to.
  public var skills: [String]
  /// The account's machines `on:` names, one line each
  /// (PLUGIN_ARCHITECTURE.md, Calls on another machine).
  public var machines: [String]
  /// Whether the model edits files with `ApplyPatchV4A` (GPT-family) rather
  /// than `StringReplace`; the Work prompt tells it only its own way.
  public var editsWithV4A: Bool

  public init(
    names: [String], plugins: [String], loaded: [String] = [], skills: [String] = [], machines: [String] = [],
    editsWithV4A: Bool = false
  ) {
    self.editsWithV4A = editsWithV4A
    self.machines = machines
    self.names = names
    self.plugins = plugins
    self.loaded = loaded
    self.skills = skills
  }
}
