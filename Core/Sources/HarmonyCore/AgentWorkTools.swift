/// What a Work reply is told about the HSR functions (PLUGIN_ARCHITECTURE.md,
/// Tool discovery). ``names``, ``plugins``, ``base`` and ``baseSkills`` are in
/// the instructions, which change only with Harmony and the installed Apps;
/// what one conversation changes (``loaded``, ``skills``, ``machines``) goes
/// into its messages, so the cached prompt before it stays as it was.
public struct AgentWorkTools: Sendable, Equatable {
  /// Every function's name, as a script calls it.
  public var names: [String]
  /// Each plugin's small description of which tools to load to use it.
  public var plugins: [String]
  /// The base runtime's functions, always loaded, each as its header and description.
  public var base: [String]
  /// The base runtime's skill.
  public var baseSkills: [String]
  /// The functions the conversation loaded, each as its header and description.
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
    names: [String], plugins: [String], base: [String] = [], baseSkills: [String] = [], loaded: [String] = [], skills: [String] = [],
    machines: [String] = [],
    editsWithV4A: Bool = false
  ) {
    self.editsWithV4A = editsWithV4A
    self.machines = machines
    self.names = names
    self.plugins = plugins
    self.base = base
    self.baseSkills = baseSkills
    self.loaded = loaded
    self.skills = skills
  }
}
