/// Tells the tools of one round that the reply wants them out of the way:
/// a message arrived that goes in at once (docs/DATA.md, Steering).
///
/// The harness gives each round's tools one, as the task-local ``current``,
/// and raises it when ``AgentProfile/interruption`` answers true. A tool
/// that waits on something that can keep going on its own (a script that
/// becomes a background job, a wait on one) checks ``isRaised`` while it
/// waits and answers at once when it is raised; any other tool ignores it
/// and finishes as usual.
public actor AgentToolInterruption {
  /// The interruption of the round the current task's tool runs in; nil
  /// outside a reply's tools.
  @TaskLocal public static var current: AgentToolInterruption?

  public private(set) var isRaised = false

  public init() {}

  /// Asks the round's waiting tools to step aside.
  public func raise() { isRaised = true }
}
