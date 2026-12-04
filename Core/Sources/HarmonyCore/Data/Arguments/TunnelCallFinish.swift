/// Arguments of `harmony-tunnel-call-finish`: a running call's answer.
public struct TunnelCallFinish: Codable, Sendable, Equatable {
  public var call: String
  public var output: String
  /// The HSR functions the script loaded with `HSR.loadTools`, as called;
  /// nil when it loaded none (PLUGIN_ARCHITECTURE.md, Tool discovery).
  public var loaded: [String]?
  /// The lists the script showed the person; nil when it showed none.
  public var shown: [ShownList]?
  /// The skills the script launched, whole; nil when it launched none.
  public var skills: [LaunchedSkill]?
  /// Whether a workspace sync, or making or removing a mount, failed; nil for
  /// every other call and from older agents.
  public var failed: Bool?
  public var at: Int64

  public init(
    call: String, output: String, loaded: [String]? = nil, shown: [ShownList]? = nil,
    skills: [LaunchedSkill]? = nil, at: Int64, failed: Bool? = nil
  ) {
    self.call = call
    self.output = output
    self.loaded = loaded
    self.shown = shown
    self.skills = skills
    self.failed = failed
    self.at = at
  }
}
